const test = require('node:test');
const assert = require('node:assert/strict');
const nacl = require('tweetnacl');
const {
  canonicalJson,
  createGateway,
  verifySignedPacket,
} = require('./server');

const signingKey = nacl.sign.keyPair.fromSeed(new Uint8Array(32).fill(7));

function signedSos({
  packetId,
  nodeId,
  latitude,
  headcount,
  severity,
  category = 'TRAPPED',
}) {
  const payload = {
    packet_id: packetId,
    type: 'SOS',
    origin_node_id: nodeId,
    category,
    severity,
    headcount,
    transcript: `${headcount} people need rescue`,
    battery_pct: 42,
    estimated_floor: 3,
    latitude,
    longitude: 0,
    created_at: '2026-01-01T00:00:00.000Z',
  };
  const signature = nacl.sign.detached(
    new Uint8Array(Buffer.from(canonicalJson(payload), 'utf8')),
    signingKey.secretKey,
  );
  return {
    payload,
    public_key: Buffer.from(signingKey.publicKey).toString('hex'),
    signature: Buffer.from(signature).toString('hex'),
    ttl: 7,
    hop_chain: [nodeId, 'gateway-1'],
    hop_locations: [
      { node_id: nodeId, latitude, longitude: 0 },
      { node_id: 'gateway-1', latitude: latitude + 0.00001, longitude: 0 },
    ],
  };
}

async function withGateway(run) {
  const gateway = createGateway({ signingSeedHex: '07'.repeat(32) });
  await new Promise((resolve) => gateway.server.listen(0, '127.0.0.1', resolve));
  const address = gateway.server.address();
  try {
    await run(`http://127.0.0.1:${address.port}`, gateway);
  } finally {
    await new Promise((resolve, reject) =>
      gateway.server.close((error) => (error ? reject(error) : resolve())),
    );
    gateway.webSocketServer.close();
  }
}

test('sync verifies signatures, deduplicates packet IDs, and clusters within 50m', async () => {
  await withGateway(async (url) => {
    const batch = [
      signedSos({
        packetId: 'incident-a',
        nodeId: 'node-a',
        latitude: 0,
        headcount: 2,
        severity: 6,
      }),
      signedSos({
        packetId: 'incident-b',
        nodeId: 'node-b',
        latitude: 0.0002,
        headcount: 3,
        severity: 9,
        category: 'FIRE',
      }),
      signedSos({
        packetId: 'incident-c',
        nodeId: 'node-c',
        latitude: 0.001,
        headcount: 1,
        severity: 4,
        category: 'RESOURCE',
      }),
    ];
    const response = await fetch(`${url}/api/mesh/sync`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ nodeId: 'gateway-1', packets: batch }),
    });
    assert.equal(response.status, 200);
    const firstSync = await response.json();
    assert.equal(firstSync.accepted, 3);
    assert.equal(firstSync.clusters.length, 2);

    const clustered = firstSync.clusters.find(
      (incident) => incident.packets.length === 2,
    );
    assert.ok(clustered);
    assert.equal(clustered.headcount, 5);
    assert.equal(clustered.maxSeverity, 9);
    assert.equal(clustered.category, 'FIRE');

    const duplicateResponse = await fetch(`${url}/api/mesh/sync`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ nodeId: 'gateway-1', packets: [batch[0]] }),
    });
    const duplicateSync = await duplicateResponse.json();
    assert.equal(duplicateSync.accepted, 0);
    assert.equal(duplicateSync.clusters[0].headcount, 5);
  });
});

test('invalid signatures are rejected and dispatch ACKs are signed with reverse routes', async () => {
  await withGateway(async (url, gateway) => {
    const packet = signedSos({
      packetId: 'dispatch-me',
      nodeId: 'victim-node',
      latitude: 40,
      headcount: 1,
      severity: 10,
    });
    const tampered = structuredClone(packet);
    tampered.payload.severity = 1;
    const rejected = await fetch(`${url}/api/mesh/sync`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ nodeId: 'gateway-1', packets: [tampered] }),
    });
    assert.equal(rejected.status, 400);

    const sync = await fetch(`${url}/api/mesh/sync`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ nodeId: 'gateway-1', packets: [packet] }),
    });
    const clusterId = (await sync.json()).clusters[0].incidentId;
    const dispatched = await fetch(`${url}/api/mesh/dispatch`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({
        clusterId,
        responderUnitId: 'UNIT-7',
        etaMinutes: 12,
      }),
    });
    assert.equal(dispatched.status, 201);
    const dispatchBody = await dispatched.json();
    assert.equal(dispatchBody.acknowledgements.length, 1);
    const acknowledgement = dispatchBody.acknowledgements[0];
    assert.equal(verifySignedPacket(acknowledgement), true);
    assert.deepEqual(acknowledgement.payload.reverse_route, [
      'gateway-1',
      'victim-node',
    ]);
    assert.equal(acknowledgement.payload.target_node_id, 'victim-node');
    assert.equal(acknowledgement.payload.responder_unit_id, 'UNIT-7');
    assert.equal(acknowledgement.public_key, gateway.backendPublicKey);

    const polled = await fetch(
      `${url}/api/mesh/dispatches?nodeId=gateway-1`,
    );
    assert.equal((await polled.json()).dispatches.length, 1);
  });
});
