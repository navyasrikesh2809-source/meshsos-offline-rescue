import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../services/crypto_service.dart';
import '../services/edge_triage_service.dart';
import '../services/mesh_dtn_engine.dart';
import '../services/packet_store.dart';

class SosBeaconScreen extends StatefulWidget {
  const SosBeaconScreen({super.key});

  @override
  State<SosBeaconScreen> createState() => _SosBeaconScreenState();
}

class _SosBeaconScreenState extends State<SosBeaconScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;
  final _triage = EdgeTriageService();
  final _logs = <String>[];
  final _transcript = TextEditingController();
  final _crypto = CryptoService();
  final _store = PacketStore();
  MeshDtnEngine? _engine;
  StreamSubscription<String>? _logSubscription;
  StreamSubscription<int>? _peerSubscription;
  StreamSubscription<Map<String, dynamic>>? _ackSubscription;
  TriageResult? _lastTriage;
  bool _booting = true;
  bool _recording = false;
  bool _sending = false;
  bool _showDemoToggle = false;
  bool _demoEnabled = false;
  bool _demoAck = false;
  bool _rescueDispatched = false;
  int _peerCount = 0;
  String _status = 'Starting secure offline mesh...';
  String? _error;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
      lowerBound: 0.94,
      upperBound: 1.05,
    )..repeat(reverse: true);
    unawaited(_boot());
  }

  Future<void> _boot() async {
    try {
      await _crypto.initialize();
      await _store.initialize();
      final engine = MeshDtnEngine(crypto: _crypto, store: _store);
      _engine = engine;
      _logSubscription = engine.logs.listen(_addLog);
      _peerSubscription = engine.peerCounts.listen((count) {
        if (mounted) setState(() => _peerCount = count);
      });
      _ackSubscription = engine.acknowledgements.listen((packet) {
        if (!mounted) return;
        setState(() {
          _rescueDispatched = true;
          _demoAck = false;
        });
        final payload = packet['payload'] as Map<String, dynamic>;
        _addLog(
          'Responder ${payload['responder_unit_id']} dispatched; '
          'ETA ${payload['eta_minutes']} min.',
        );
      });
      await engine.start();
      if (mounted) {
        setState(() {
          _booting = false;
          _status = 'Mesh ready · ${engine.nodeId}';
          _peerCount = engine.peerCount;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _booting = false;
          _error = error.toString();
          _status = 'Mesh is not ready';
        });
      }
    }
  }

  Future<void> _sendPanic() async {
    await _sendTranscript(
      _transcript.text.trim().isEmpty
          ? 'Emergency, please send rescue help.'
          : _transcript.text.trim(),
    );
  }

  Future<void> _sendTranscript(String transcript) async {
    final engine = _engine;
    if (engine == null) {
      _showError('Mesh initialization is still in progress.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
      _rescueDispatched = false;
      _demoAck = false;
    });
    try {
      final triage = await _triage.triage(transcript);
      final packet = await engine.sendSos(
        triage.toPayload(packetId: const Uuid().v4(), nodeId: engine.nodeId),
      );
      if (mounted) {
        setState(() {
          _lastTriage = triage;
          _transcript.text = triage.transcript;
          _status = 'SOS queued · signed · ${packet['hop_chain'].length} hop';
        });
      }
    } catch (error) {
      _showError(error.toString());
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _toggleVoiceTriage() async {
    if (_recording) {
      await _triage.stopListening();
      if (mounted) setState(() => _recording = false);
      if (_transcript.text.trim().isNotEmpty) {
        await _sendTranscript(_transcript.text);
      } else {
        _showError('No speech was recognized. Tap Voice Triage and try again.');
      }
      return;
    }
    try {
      setState(() {
        _transcript.clear();
        _error = null;
        _recording = true;
      });
      await _triage.startListening(
        onTranscript: (value) {
          if (mounted) setState(() => _transcript.text = value);
        },
        onError: (message) {
          if (mounted) {
            setState(() {
              _recording = false;
              _error = message;
            });
          }
        },
      );
    } catch (error) {
      if (mounted) setState(() => _recording = false);
      _showError(error.toString());
    }
  }

  Future<void> _runStageDemo() async {
    setState(() {
      _demoAck = false;
      _rescueDispatched = false;
    });
    _addLog('DEMO · Node A → Node B → Gateway (simulated route)');
    await Future<void>.delayed(const Duration(milliseconds: 700));
    if (!mounted) return;
    _addLog('DEMO · signed dispatch ACK → Node B → Node A (simulated)');
    setState(() {
      _demoAck = true;
      _status = 'Stage demo complete · simulation only';
    });
  }

  void _addLog(String message) {
    if (!mounted) return;
    setState(() {
      _logs.insert(0, '${TimeOfDay.now().format(context)}  $message');
      if (_logs.length > 12) _logs.removeLast();
    });
  }

  void _showError(String error) {
    if (!mounted) return;
    setState(() => _error = error);
    _addLog('ERROR · $error');
  }

  @override
  void dispose() {
    _pulse.dispose();
    _transcript.dispose();
    unawaited(_triage.stopListening());
    unawaited(_logSubscription?.cancel());
    unawaited(_peerSubscription?.cancel());
    unawaited(_ackSubscription?.cancel());
    if (_engine != null) unawaited(_engine!.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final triage = _lastTriage;
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              GestureDetector(
                onLongPress: () =>
                    setState(() => _showDemoToggle = !_showDemoToggle),
                child: Row(
                  children: [
                    const Icon(Icons.hub_outlined, color: Color(0xFFFF554D)),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'MeshSOS',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                    _PeerBadge(count: _peerCount),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(_status, style: const TextStyle(color: Colors.white60)),
              if (_booting) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(minHeight: 2),
              ],
              if (_error != null) ...[
                const SizedBox(height: 14),
                _MessageBanner(
                  color: const Color(0xFF50201D),
                  icon: Icons.warning_amber_rounded,
                  text: _error!,
                ),
              ],
              if (_rescueDispatched || _demoAck) ...[
                const SizedBox(height: 14),
                _MessageBanner(
                  color: const Color(0xFF123C2A),
                  icon: Icons.verified_rounded,
                  text: _demoAck
                      ? 'RESCUE DISPATCHED · STAGE SIMULATION'
                      : 'RESCUE DISPATCHED · VERIFIED ACK',
                ),
              ],
              const SizedBox(height: 28),
              Center(
                child: AnimatedBuilder(
                  animation: _pulse,
                  builder: (context, child) => Transform.scale(
                    scale: _pulse.value,
                    child: child,
                  ),
                  child: Semantics(
                    button: true,
                    label: 'Send emergency SOS',
                    child: GestureDetector(
                      onTap: _sending || _booting ? null : _sendPanic,
                      child: Container(
                        width: math.min(
                          MediaQuery.sizeOf(context).width * 0.62,
                          240,
                        ),
                        height: math.min(
                          MediaQuery.sizeOf(context).width * 0.62,
                          240,
                        ),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFFB91C1C),
                          border: Border.all(
                            color: const Color(0xFFFF6B64),
                            width: 3,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x55FF332B),
                              blurRadius: 42,
                              spreadRadius: 8,
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(
                              Icons.sos_rounded,
                              size: 78,
                              color: Colors.white,
                            ),
                            Text(
                              _sending ? 'SENDING' : 'PANIC SOS',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 19,
                                letterSpacing: 1.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const Center(
                child: Text(
                  'Tap to sign and queue an SOS offline',
                  style: TextStyle(color: Colors.white54),
                ),
              ),
              const SizedBox(height: 24),
              OutlinedButton.icon(
                onPressed: _sending ? null : _toggleVoiceTriage,
                icon: Icon(_recording ? Icons.stop_circle : Icons.mic_none),
                label: Text(
                  _recording ? 'Stop and send triage' : 'Voice triage · on-device',
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(
                    color: _recording
                        ? const Color(0xFFFF554D)
                        : Colors.white24,
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
              ),
              if (_transcript.text.isNotEmpty || _recording) ...[
                const SizedBox(height: 12),
                _SectionCard(
                  title: _recording ? 'LISTENING ON DEVICE' : 'VOICE TRANSCRIPT',
                  child: Text(
                    _transcript.text.isEmpty
                        ? 'Speak clearly; tap stop to review and send.'
                        : _transcript.text,
                    style: const TextStyle(color: Colors.white70, height: 1.4),
                  ),
                ),
              ],
              if (triage != null) ...[
                const SizedBox(height: 12),
                _SectionCard(
                  title: 'TRIAGE SNAPSHOT',
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _Tag('${triage.category} · ${triage.severity}/10'),
                      _Tag('${triage.headcount} people'),
                      _Tag(
                        triage.batteryPct == null
                            ? 'Battery unavailable'
                            : '${triage.batteryPct}% battery',
                      ),
                      if (triage.pressureHpa == null)
                        const _Tag('Barometer unavailable'),
                      if (triage.estimatedFloor != null)
                        _Tag('Approx. floor ${triage.estimatedFloor}'),
                      if (triage.latitude != null)
                        _Tag('GPS ${triage.latitude!.toStringAsFixed(4)}'),
                      if (triage.latitude == null)
                        const _Tag('GPS unavailable'),
                    ],
                  ),
                ),
              ],
              if (_showDemoToggle) ...[
                const SizedBox(height: 12),
                _SectionCard(
                  title: 'STAGE DEMO CONTROLS',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Enable simulator'),
                        subtitle: const Text(
                          'Long-press the title to hide these controls.',
                        ),
                        value: _demoEnabled,
                        onChanged: (value) =>
                            setState(() => _demoEnabled = value),
                      ),
                      if (_demoEnabled)
                        OutlinedButton.icon(
                          onPressed: _runStageDemo,
                          icon: const Icon(Icons.route_outlined),
                          label: const Text('Simulate multi-hop + ACK'),
                        ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 18),
              _SectionCard(
                title: 'PACKET HOP LOG',
                trailing: Text(
                  '${_logs.length} events',
                  style: const TextStyle(color: Colors.white38, fontSize: 12),
                ),
                child: _logs.isEmpty
                    ? const Text(
                        'Waiting for nearby peers and SOS packets.',
                        style: TextStyle(color: Colors.white54),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: _logs
                            .map(
                              (entry) => Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Text(
                                  entry,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                    height: 1.35,
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
              ),
              if (_engine != null &&
                  const String.fromEnvironment('BACKEND_PUBLIC_KEY').isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 14),
                  child: Text(
                    'Dispatch ACK verification is disabled until BACKEND_PUBLIC_KEY is pinned at build time.',
                    style: TextStyle(color: Colors.white38, fontSize: 11),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PeerBadge extends StatelessWidget {
  const _PeerBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFF111719),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white12),
        ),
        child: Row(
          children: [
            const Icon(Icons.bluetooth_connected, size: 16, color: Colors.tealAccent),
            const SizedBox(width: 6),
            Text('$count peers'),
          ],
        ),
      );
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.child, this.trailing});

  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFF101214),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white54,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.1,
                    ),
                  ),
                ),
                trailing ?? const SizedBox.shrink(),
              ],
            ),
            const SizedBox(height: 10),
            child,
          ],
        ),
      );
}

class _MessageBanner extends StatelessWidget {
  const _MessageBanner({
    required this.color,
    required this.icon,
    required this.text,
  });

  final Color color;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(icon, color: Colors.white),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.4,
                ),
              ),
            ),
          ],
        ),
      );
}

class _Tag extends StatelessWidget {
  const _Tag(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.white10,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Text(label, style: const TextStyle(fontSize: 12)),
      );
}
