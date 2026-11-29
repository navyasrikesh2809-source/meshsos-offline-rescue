import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:path_provider/path_provider.dart';

class CryptoService {
  CryptoService({this.storageDirectory});

  static const _identityFileName = 'meshsos_identity.json';
  static final _algorithm = Ed25519();

  final Directory? storageDirectory;
  late final SimpleKeyPair _keyPair;
  late final String publicKeyHex;

  String get nodeId => 'node-${publicKeyHex.substring(0, 12)}';

  Future<void> initialize() async {
    final directory = storageDirectory ?? await getApplicationSupportDirectory();
    final file = File(
      '${directory.path}${Platform.pathSeparator}$_identityFileName',
    );

    if (await file.exists()) {
      final saved = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final privateKey = _fromHex(saved['private_key'] as String);
      final publicKey = _fromHex(saved['public_key'] as String);
      _keyPair = SimpleKeyPairData(
        privateKey,
        publicKey: SimplePublicKey(publicKey, type: KeyPairType.ed25519),
        type: KeyPairType.ed25519,
      );
      publicKeyHex = _toHex(publicKey);
      return;
    }

    await directory.create(recursive: true);
    final generated = await _algorithm.newKeyPair();
    final keyPairData = await generated.extract();
    final privateKey = keyPairData.bytes;
    final publicKey = keyPairData.publicKey.bytes;
    final temporaryFile = File('${file.path}.tmp');
    await temporaryFile.writeAsString(
      jsonEncode({
        'private_key': _toHex(privateKey),
        'public_key': _toHex(publicKey),
      }),
      flush: true,
    );
    await temporaryFile.rename(file.path);

    _keyPair = generated;
    publicKeyHex = _toHex(publicKey);
  }

  Future<Map<String, dynamic>> signPayload(
    Map<String, dynamic> payload, {
    Map<String, dynamic> routing = const {},
  }) async {
    final signature = await _algorithm.sign(
      utf8.encode(canonicalJson(payload)),
      keyPair: _keyPair,
    );
    return {
      'payload': payload,
      'public_key': publicKeyHex,
      'signature': _toHex(signature.bytes),
      ...routing,
    };
  }

  Future<bool> verifyPacket(
    Map<String, dynamic> packet, {
    String? trustedPublicKeyHex,
  }) async {
    try {
      final payload = packet['payload'];
      final publicKeyHex = packet['public_key'];
      final signatureHex = packet['signature'];
      if (payload is! Map ||
          publicKeyHex is! String ||
          signatureHex is! String ||
          (trustedPublicKeyHex != null &&
              publicKeyHex.toLowerCase() != trustedPublicKeyHex.toLowerCase())) {
        return false;
      }

      final publicKey = _fromHex(publicKeyHex);
      final signatureBytes = _fromHex(signatureHex);
      if (publicKey.length != 32 || signatureBytes.length != 64) {
        return false;
      }

      return await _algorithm.verify(
        utf8.encode(canonicalJson(Map<String, dynamic>.from(payload))),
        signature: Signature(
          signatureBytes,
          publicKey: SimplePublicKey(publicKey, type: KeyPairType.ed25519),
        ),
      );
    } on FormatException {
      return false;
    } on TypeError {
      return false;
    }
  }

  static String canonicalJson(Object? value) {
    return jsonEncode(_canonicalize(value));
  }

  static Object? _canonicalize(Object? value) {
    if (value is Map) {
      final keys = value.keys.map((key) => key.toString()).toList()..sort();
      return {
        for (final key in keys) key: _canonicalize(value[key]),
      };
    }
    if (value is List) {
      return value.map(_canonicalize).toList();
    }
    return value;
  }

  static String _toHex(List<int> bytes) =>
      bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

  static List<int> _fromHex(String value) {
    if (value.length.isOdd) {
      throw const FormatException('Hex input must have an even length.');
    }
    return [
      for (var index = 0; index < value.length; index += 2)
        int.parse(value.substring(index, index + 2), radix: 16),
    ];
  }
}
