import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:nearby_connections/nearby_connections.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:uuid/uuid.dart';

import 'bloom_filter.dart';
import 'crypto_service.dart';
import 'packet_store.dart';

class MeshDtnEngine {
  MeshDtnEngine({
    required this.crypto,
    required this.store,
    String? backendUrl,
    String? backendPublicKey,
    Nearby? nearby,
    http.Client? httpClient,
  }) : _backendUrl = (backendUrl ??
               const String.fromEnvironment(
                 'BACKEND_URL',
                 defaultValue: 'http://10.0.2.2:4000',
               ))
           .replaceFirst(RegExp(r'/$'), ''),
       _backendPublicKey = (backendPublicKey ??
               const String.fromEnvironment('BACKEND_PUBLIC_KEY'))
           .trim(),
       _nearby = nearby ?? Nearby(),
       _http = httpClient ?? http.Client();

  static const _serviceId = 'com.meshsos.mobile';
  static const _initialTtl = 10;

  final CryptoService crypto;
  final PacketStore store;
  final String _backendUrl;
  final String _backendPublicKey;
  final Nearby _nearby;
  final http.Client _http;
  final BloomFilter _seen = BloomFilter();
  final Set<String> _connectedEndpoints = {};
  final Map<String, String> _endpointNames = {};
  final Map<String, Set<String>> _sentIdsByEndpoint = {};
  final _logController = StreamController<String>.broadcast();
  final _ackController = StreamController<Map<String, dynamic>>.broadcast();
  final _peerController = StreamController<int>.broadcast();

  Timer? _gatewayTimer;
  bool _syncInProgress = false;
  bool _started = false;
  bool _disposed = false;

  String get nodeId => crypto.nodeId;
  int get peerCount => _connectedEndpoints.length;
  Stream<String> get logs => _logController.stream;
  Stream<Map<String, dynamic>> get acknowledgements => _ackController.stream;
  Stream<int> get peerCounts => _peerController.stream;

  Future<void> start() async {
    if (_started) return;
    await _requestMeshPermissions();
    for (final packet in await store.all()) {
      final payload = packet['payload'];
      if (payload is Map && payload['packet_id'] is String) {
        _seen.add(payload['packet_id'] as String);
      }
    }

    final advertisingStarted = await _nearby.startAdvertising(
      nodeId,
      Strategy.P2P_CLUSTER,
      serviceId: _serviceId,
      onConnectionInitiated: _acceptConnection,
      onConnectionResult: _onConnectionResult,
      onDisconnected: _onDisconnected,
    );
    final discoveryStarted = await _nearby.startDiscovery(
      nodeId,
      Strategy.P2P_CLUSTER,
      serviceId: _serviceId,
      onEndpointFound: _onEndpointFound,
      onEndpointLost: (_) {},
    );
    if (!advertisingStarted || !discoveryStarted) {
      await _nearby.stopAdvertising();
      await _nearby.stopDiscovery();
      await _nearby.stopAllEndpoints();
      throw StateError(
        'Nearby discovery could not start. Check Bluetooth, Wi-Fi, and location settings.',
      );
    }
    _started = true;
    _log('Mesh discovery active as $nodeId');
    _gatewayTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => unawaited(_syncWithGateway()),
    );
    unawaited(_syncWithGateway());
  }

  Future<Map<String, dynamic>> sendSos(Map<String, dynamic> payload) async {
    final data = Map<String, dynamic>.from(payload);
    data.putIfAbsent('packet_id', () => const Uuid().v4());
    data['type'] = 'SOS';
    data['origin_node_id'] = nodeId;
    final packet = await crypto.signPayload(
      data,
      routing: {
        'ttl': _initialTtl,
        'hop_chain': [nodeId],
        'hop_locations': [
          if (data['latitude'] is num && data['longitude'] is num)
            {
              'node_id': nodeId,
              'latitude': data['latitude'],
              'longitude': data['longitude'],
            },
        ],
      },
    );
    await store.save(packet, score: priorityScore(packet));
    _seen.add(data['packet_id'] as String);
    await _broadcastQueued();
    _log('SOS ${data['packet_id']} queued and signed (${data['severity']}/10)');
    unawaited(_syncWithGateway());
    return packet;
  }

  Future<void> _requestMeshPermissions() async {
    if (!Platform.isAndroid) return;
    final permissions = <Permission>[
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.bluetoothAdvertise,
      Permission.locationWhenInUse,
      Permission.nearbyWifiDevices,
    ];
    final statuses = await permissions.request();
    final denied = statuses.entries
        .where((entry) => !entry.value.isGranted)
        .map((entry) => entry.key.toString())
        .toList();
    if (denied.isNotEmpty) {
      throw StateError('Required mesh permissions were not granted: $denied');
    }
  }

  void _onEndpointFound(String endpointId, String endpointName, String _) {
    if (_connectedEndpoints.contains(endpointId)) return;
    _endpointNames[endpointId] = endpointName;
    unawaited(
      _nearby.requestConnection(
        nodeId,
        endpointId,
        onConnectionInitiated: _acceptConnection,
        onConnectionResult: _onConnectionResult,
        onDisconnected: _onDisconnected,
      ),
    );
  }

  void _acceptConnection(String endpointId, ConnectionInfo _) {
    unawaited(
      _nearby.acceptConnection(
        endpointId,
        onPayLoadRecieved: _onPayloadReceived,
      ),
    );
  }

  void _onConnectionResult(String endpointId, Status status) {
    if (status != Status.CONNECTED) {
      _log('Connection to ${_endpointNames[endpointId] ?? endpointId} failed.');
      return;
    }
    _connectedEndpoints.add(endpointId);
    _sentIdsByEndpoint[endpointId] = {};
    _peerController.add(peerCount);
    _log('Connected to ${_endpointNames[endpointId] ?? endpointId}');
    unawaited(_flushToEndpoint(endpointId));
  }

  void _onDisconnected(String endpointId) {
    _connectedEndpoints.remove(endpointId);
    _endpointNames.remove(endpointId);
    _sentIdsByEndpoint.remove(endpointId);
    _peerController.add(peerCount);
    _log('Peer disconnected.');
  }

  void _onPayloadReceived(String endpointId, Payload payload) {
    final bytes = payload.bytes;
    if (payload.type != PayloadType.BYTES || bytes == null) return;
    unawaited(_handlePacket(endpointId, bytes));
  }

  Future<void> _handlePacket(String endpointId, Uint8List bytes) async {
    try {
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map<String, dynamic>) {
        _log('Rejected malformed mesh packet.');
        return;
      }
      final packet = decoded;
      final payload = packet['payload'];
      final packetId = payload is Map ? payload['packet_id'] : null;
      if (payload is! Map<String, dynamic> || packetId is! String) {
        _log('Rejected packet without a payload ID.');
        return;
      }
      final isAck = payload['type'] == 'RESCUE_DISPATCHED';
      final trustedKey = isAck ? _backendPublicKey : null;
      if (isAck && _backendPublicKey.isEmpty) {
        _log('Rejected dispatch ACK: configure BACKEND_PUBLIC_KEY to pin the gateway signer.');
        return;
      }
      if (!await crypto.verifyPacket(packet, trustedPublicKeyHex: trustedKey)) {
        _log('Rejected packet with an invalid or untrusted signature.');
        return;
      }
      if (_seen.mightContain(packetId) && await store.contains(packetId)) return;

      final received = Map<String, dynamic>.from(packet);
      if (isAck) {
        await store.save(received, score: 0);
        _seen.add(packetId);
        await _routeAcknowledgement(received);
        return;
      }
      if (payload['type'] != 'SOS') {
        _log('Rejected packet with unsupported type ${payload['type']}.');
        return;
      }

      final ttl = received['ttl'];
      final chain = received['hop_chain'];
      if (ttl is! int || chain is! List || chain.any((hop) => hop is! String)) {
        _log('Rejected SOS packet with invalid routing metadata.');
        return;
      }
      final hopChain = chain.cast<String>();
      if (hopChain.contains(nodeId)) return;
      final updatedChain = [...hopChain, nodeId];
      received['ttl'] = ttl > 0 ? ttl - 1 : 0;
      received['hop_chain'] = updatedChain;
      final currentPosition = await Geolocator.getLastKnownPosition();
      if (currentPosition != null) {
        final locations = received['hop_locations'];
        final updatedLocations = locations is List
            ? List<dynamic>.from(locations)
            : <dynamic>[];
        updatedLocations.add({
          'node_id': nodeId,
          'latitude': currentPosition.latitude,
          'longitude': currentPosition.longitude,
        });
        received['hop_locations'] = updatedLocations;
      }

      await store.save(received, score: priorityScore(received));
      _seen.add(packetId);
      _log('Verified SOS relayed via ${updatedChain.join(' -> ')}');
      if (ttl > 0) await _broadcastQueued(exceptEndpoint: endpointId);
      unawaited(_syncWithGateway());
    } on FormatException catch (error) {
      _log('Rejected malformed mesh JSON: ${error.message}');
    } on PlatformException catch (error) {
      _log('Mesh receive failed: ${error.message ?? error.code}');
    } on StateError catch (error) {
      _log('Mesh packet rejected: ${error.message}');
    }
  }

  Future<void> _routeAcknowledgement(Map<String, dynamic> packet) async {
    final payload = packet['payload'] as Map<String, dynamic>;
    final target = payload['target_node_id'];
    final route = payload['reverse_route'];
    if (target == nodeId) {
      _ackController.add(packet);
      _log('RESCUE DISPATCHED confirmed for this device.');
      return;
    }
    if (route is! List || route.any((hop) => hop is! String)) {
      _log('Dispatch ACK has an invalid reverse route.');
      return;
    }
    final routeNodes = route.cast<String>();
    final currentIndex = routeNodes.indexOf(nodeId);
    if (currentIndex < 0 || currentIndex + 1 >= routeNodes.length) {
      _log('Dispatch ACK is not addressed to this route.');
      return;
    }
    final nextNode = routeNodes[currentIndex + 1];
    String? endpoint;
    for (final entry in _endpointNames.entries) {
      if (entry.value == nextNode) {
        endpoint = entry.key;
        break;
      }
    }
    if (endpoint == null) {
      _log('Waiting for reverse-route peer $nextNode.');
      return;
    }
    await _sendToEndpoint(endpoint, packet);
    _log('Dispatch ACK routed to $nextNode.');
  }

  Future<void> _broadcast(
    Map<String, dynamic> packet, {
    String? exceptEndpoint,
  }) async {
    for (final endpoint in _connectedEndpoints.toList()) {
      if (endpoint != exceptEndpoint) {
        await _sendToEndpoint(endpoint, packet);
      }
    }
  }

  Future<void> _broadcastQueued({String? exceptEndpoint}) async {
    for (final packet in await store.all()) {
      final payload = packet['payload'];
      if (payload is! Map<String, dynamic> ||
          payload['type'] != 'SOS' ||
          packet['ttl'] is! int ||
          (packet['ttl'] as int) <= 0) {
        continue;
      }
      await _broadcast(packet, exceptEndpoint: exceptEndpoint);
    }
  }

  Future<void> _sendToEndpoint(
    String endpointId,
    Map<String, dynamic> packet,
  ) async {
    final payload = packet['payload'] as Map<String, dynamic>;
    final packetId = payload['packet_id'] as String;
    final sent = _sentIdsByEndpoint[endpointId] ??= {};
    if (sent.contains(packetId)) return;
    try {
      await _nearby.sendBytesPayload(
        endpointId,
        Uint8List.fromList(utf8.encode(jsonEncode(packet))),
      );
      sent.add(packetId);
    } on PlatformException catch (error) {
      _log('Could not send to ${_endpointNames[endpointId] ?? endpointId}: '
          '${error.message ?? error.code}');
    }
  }

  Future<void> _flushToEndpoint(String endpointId) async {
    for (final packet in await store.all()) {
      if (packet['payload'] is! Map<String, dynamic>) continue;
      if (packet['payload']['type'] == 'RESCUE_DISPATCHED') {
        await _routeAcknowledgement(packet);
      } else {
        await _sendToEndpoint(endpointId, packet);
      }
    }
  }

  Future<void> _syncWithGateway() async {
    if (_syncInProgress || _disposed) return;
    _syncInProgress = true;
    try {
      final health = await _http
          .get(Uri.parse('$_backendUrl/api/mesh/health'))
          .timeout(const Duration(seconds: 5));
      if (health.statusCode != 200) {
        _log('Gateway health check returned ${health.statusCode}.');
        return;
      }
      final packets = (await store.all())
          .where((packet) =>
              packet['payload'] is Map<String, dynamic> &&
              packet['payload']['type'] == 'SOS')
          .toList();
      final response = await _http
          .post(
            Uri.parse('$_backendUrl/api/mesh/sync'),
            headers: {'content-type': 'application/json'},
            body: jsonEncode({'nodeId': nodeId, 'packets': packets}),
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        _log('Gateway sync returned ${response.statusCode}: ${response.body}');
        return;
      }
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final dispatches = body['dispatches'];
      if (dispatches is List) {
        for (final item in dispatches) {
          if (item is Map<String, dynamic>) await _handleBackendAck(item);
        }
      }
      _log('Gateway sync complete (${body['accepted'] ?? 0} packets accepted).');
    } on SocketException catch (error) {
      _log('Gateway offline: ${error.message}');
    } on TimeoutException {
      _log('Gateway sync timed out; packets remain queued offline.');
    } on FormatException catch (error) {
      _log('Gateway returned invalid JSON: ${error.message}');
    } on http.ClientException catch (error) {
      _log('Gateway connection failed: ${error.message}');
    } finally {
      _syncInProgress = false;
    }
  }

  Future<void> _handleBackendAck(Map<String, dynamic> packet) async {
    if (_backendPublicKey.isEmpty ||
        !await crypto.verifyPacket(
          packet,
          trustedPublicKeyHex: _backendPublicKey,
        )) {
      _log('Rejected backend ACK: signature did not match the pinned key.');
      return;
    }
    final payload = packet['payload'];
    if (payload is! Map<String, dynamic> ||
        payload['type'] != 'RESCUE_DISPATCHED' ||
        payload['packet_id'] is! String) {
      _log('Rejected malformed backend dispatch ACK.');
      return;
    }
    final packetId = payload['packet_id'] as String;
    if (_seen.mightContain(packetId) && await store.contains(packetId)) return;
    await store.save(packet, score: 0);
    _seen.add(packetId);
    await _routeAcknowledgement(packet);
  }

  static double priorityScore(Map<String, dynamic> packet) {
    final payload = packet['payload'] as Map<String, dynamic>;
    final severity = (payload['severity'] as num?)?.toDouble() ?? 1;
    final battery = (payload['battery_pct'] as num?)?.toDouble() ?? 100;
    final route = packet['hop_chain'];
    final hopCount = route is List ? route.length - 1 : 0;
    return (severity * 10) + ((100 - battery) * 0.2) - (hopCount * 0.5);
  }

  void _log(String message) {
    debugPrint(message);
    if (!_logController.isClosed) _logController.add(message);
  }

  Future<void> dispose() async {
    _disposed = true;
    _gatewayTimer?.cancel();
    if (_started) {
      await _nearby.stopAdvertising();
      await _nearby.stopDiscovery();
      await _nearby.stopAllEndpoints();
    }
    _http.close();
    await _logController.close();
    await _ackController.close();
    await _peerController.close();
  }
}
