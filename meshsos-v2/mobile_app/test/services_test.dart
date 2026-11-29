import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/services/bloom_filter.dart';
import 'package:mobile_app/services/crypto_service.dart';
import 'package:mobile_app/services/edge_triage_service.dart';
import 'package:mobile_app/services/mesh_dtn_engine.dart';

void main() {
  test('Bloom filter remembers inserted IDs without rejecting unseen IDs', () {
    final filter = BloomFilter(expectedItems: 100, falsePositiveRate: 0.001);
    for (var index = 0; index < 100; index++) {
      filter.add('packet-$index');
    }

    for (var index = 0; index < 100; index++) {
      expect(filter.mightContain('packet-$index'), isTrue);
    }
    expect(filter.mightContain('not-inserted'), isFalse);
  });

  test('Ed25519 identity persists and detects payload tampering', () async {
    final directory = await Directory.systemTemp.createTemp('meshsos-keys-');
    addTearDown(() => directory.delete(recursive: true));

    final first = CryptoService(storageDirectory: directory);
    await first.initialize();
    final payload = {'packet_id': 'packet-1', 'severity': 9, 'type': 'SOS'};
    final packet = await first.signPayload(payload);
    expect(
      await first.verifyPacket(
        packet,
        trustedPublicKeyHex: first.publicKeyHex,
      ),
      isTrue,
    );

    final restored = CryptoService(storageDirectory: directory);
    await restored.initialize();
    expect(restored.publicKeyHex, first.publicKeyHex);
    final tampered = {
      ...packet,
      'payload': {...payload, 'severity': 1},
    };
    expect(await restored.verifyPacket(tampered), isFalse);
    expect(
      await restored.verifyPacket(
        packet,
        trustedPublicKeyHex: List.filled(32, '00').join(),
      ),
      isFalse,
    );
  });

  test('priority score uses severity, battery, and hop count', () {
    final score = MeshDtnEngine.priorityScore({
      'payload': {'severity': 8, 'battery_pct': 50},
      'hop_chain': ['node-a', 'node-b', 'gateway'],
    });

    expect(score, 89);
  });

  test('triage extracts spoken number words and emergency category', () {
    const report = 'Two people trapped, one injured and bleeding';

    expect(EdgeTriageService.headcountFor(report), 2);
    expect(EdgeTriageService.categoryFor(report), 'TRAPPED');
    expect(EdgeTriageService.severityFor(report), 9);
    expect(EdgeTriageService.headcountFor('there are 14 people'), 14);
  });
}
