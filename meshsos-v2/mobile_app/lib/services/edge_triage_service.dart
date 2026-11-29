import 'dart:async';
import 'dart:math' as math;

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:speech_to_text/speech_to_text.dart';

class TriageResult {
  const TriageResult({
    required this.category,
    required this.severity,
    required this.headcount,
    required this.transcript,
    required this.batteryPct,
    this.latitude,
    this.longitude,
    this.pressureHpa,
    this.estimatedFloor,
  });

  final String category;
  final int severity;
  final int headcount;
  final String transcript;
  final int? batteryPct;
  final double? latitude;
  final double? longitude;
  final double? pressureHpa;
  final int? estimatedFloor;

  Map<String, dynamic> toPayload({
    required String packetId,
    required String nodeId,
  }) =>
      {
        'packet_id': packetId,
        'type': 'SOS',
        'origin_node_id': nodeId,
        'category': category,
        'severity': severity,
        'headcount': headcount,
        'transcript': transcript,
        'battery_pct': batteryPct,
        'latitude': latitude,
        'longitude': longitude,
        'pressure_hpa': pressureHpa,
        'estimated_floor': estimatedFloor,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      };
}

class EdgeTriageService {
  final SpeechToText _speech = SpeechToText();
  bool _speechReady = false;

  Future<void> startListening({
    required ValueChanged<String> onTranscript,
    required ValueChanged<String> onError,
  }) async {
    final microphone = await Permission.microphone.request();
    if (!microphone.isGranted) {
      throw StateError('Microphone permission is required for voice triage.');
    }
    _speechReady = await _speech.initialize(
      onError: (error) => onError(error.errorMsg),
    );
    if (!_speechReady) {
      throw StateError('Speech recognition is not available on this device.');
    }
    await _speech.listen(
      onResult: (result) => onTranscript(result.recognizedWords),
      listenOptions: SpeechListenOptions(
        onDevice: true,
        listenFor: const Duration(seconds: 25),
        pauseFor: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> stopListening() async {
    if (_speechReady) await _speech.stop();
  }

  Future<TriageResult> triage(String transcript) async {
    final text = transcript.trim();
    final positionFuture = _positionOrNull();
    final pressureFuture = _pressureOrNull();
    final batteryFuture = _batteryOrNull();
    final position = await positionFuture;
    final pressure = await pressureFuture;
    final battery = await batteryFuture;

    return TriageResult(
      category: categoryFor(text),
      severity: severityFor(text),
      headcount: headcountFor(text),
      transcript: text,
      batteryPct: battery?.clamp(0, 100).toInt(),
      latitude: position?.latitude,
      longitude: position?.longitude,
      pressureHpa: pressure,
      estimatedFloor: pressure == null ? null : _floorFromPressure(pressure),
    );
  }

  Future<Position?> _positionOrNull() async {
    try {
      return await _getPosition();
    } on LocationServiceDisabledException {
      debugPrint('Location services are disabled; SOS will omit GPS.');
      return null;
    } on PermissionDeniedException {
      debugPrint('Location permission denied; SOS will omit GPS.');
      return null;
    } on TimeoutException {
      debugPrint('Location timed out; SOS will omit GPS.');
      return null;
    } on PlatformException catch (error) {
      debugPrint('Location unavailable: ${error.message}');
      return null;
    } on MissingPluginException catch (error) {
      debugPrint('Location plugin unavailable: ${error.message}');
      return null;
    }
  }

  Future<double?> _pressureOrNull() async {
    try {
      return await _getPressure();
    } on MissingPluginException catch (error) {
      debugPrint('Barometer plugin unavailable: ${error.message}');
      return null;
    }
  }

  Future<int?> _batteryOrNull() async {
    try {
      return await Battery().batteryLevel;
    } on PlatformException catch (error) {
      debugPrint('Battery reading unavailable: ${error.message}');
      return null;
    } on MissingPluginException catch (error) {
      debugPrint('Battery plugin unavailable: ${error.message}');
      return null;
    }
  }

  Future<Position?> _getPosition() async {
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever ||
        !await Geolocator.isLocationServiceEnabled()) {
      return null;
    }
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 5),
        ),
      );
    } on TimeoutException {
      return Geolocator.getLastKnownPosition();
    }
  }

  Future<double?> _getPressure() async {
    try {
      return (await barometerEventStream()
          .first
          .timeout(const Duration(seconds: 3))).pressure;
    } on TimeoutException {
      return null;
    } on PlatformException catch (error) {
      debugPrint('Barometer unavailable: ${error.message}');
      return null;
    }
  }

  static int _floorFromPressure(double pressureHpa) =>
      math.max(0, ((1013.25 - pressureHpa) * 8.3 / 3).round()).toInt();

  static String categoryFor(String text) {
    final value = text.toLowerCase();
    if (RegExp(r'\b(fire|burning|smoke|flame)\b').hasMatch(value)) return 'FIRE';
    if (RegExp(r'\b(flood|water|drowning|surge)\b').hasMatch(value)) return 'FLOOD';
    if (RegExp(r'\b(trapped|stuck|buried|debris|rubble)\b').hasMatch(value)) {
      return 'TRAPPED';
    }
    if (RegExp(r'\b(medical|injured|bleeding|unconscious|pain|breath)\b')
        .hasMatch(value)) {
      return 'MEDICAL';
    }
    return 'RESOURCE';
  }

  static int severityFor(String text) {
    final value = text.toLowerCase();
    if (RegExp(r'\b(unconscious|not breathing|severe bleeding|collapsing)\b')
        .hasMatch(value)) {
      return 10;
    }
    if (RegExp(r'\b(urgent|critical|fire|drowning|trapped|bleeding)\b')
        .hasMatch(value)) {
      return 9;
    }
    if (RegExp(r'\b(injured|flood|smoke|pain|stuck)\b').hasMatch(value)) {
      return 7;
    }
    if (RegExp(r'\b(help|emergency|rescue)\b').hasMatch(value)) return 6;
    return 5;
  }

  static int headcountFor(String text) {
    final match = RegExp(
      r'\b(?:we are|there are|about|approximately)?\s*'
      r'(\d{1,3}|a couple of|one|two|three|four|five|six|seven|eight|nine|ten|'
      r'eleven|twelve|a dozen)\s+'
      r'(?:people|persons|person|adults|children|victims|of us)\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (match == null) return 1;
    final count = match.group(1)!.toLowerCase();
    const numberWords = {
      'one': 1,
      'two': 2,
      'three': 3,
      'four': 4,
      'five': 5,
      'six': 6,
      'seven': 7,
      'eight': 8,
      'nine': 9,
      'ten': 10,
      'eleven': 11,
      'twelve': 12,
      'a dozen': 12,
      'a couple of': 2,
    };
    return (int.tryParse(count) ?? numberWords[count] ?? 1)
        .clamp(1, 1000)
        .toInt();
  }
}
