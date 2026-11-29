const crypto = require('node:crypto');
const express = require('express');
const cors = require('cors');
const nacl = require('tweetnacl');
const { WebSocketServer } = require('ws');

const CATEGORIES = new Set(['MEDICAL', 'TRAPPED', 'FLOOD', 'FIRE', 'RESOURCE']);
const MAX_BATCH_SIZE = 100;
const MAX_HOP_COUNT = 20;
const CLUSTER_RADIUS_METERS = 50;

function canonicalize(value) {
  if (Array.isArray(value)) return value.map(canonicalize);
  if (value && typeof value === 'object') {
    return Object.fromEntries(
      Object.keys(value)
        .sort()
        .map((key) => [key, canonicalize(value[key])]),
    );
  }
  return value;
}

function canonicalJson(value) {
  return JSON.stringify(canonicalize(value));
}

function hexBytes(value, expectedLength) {
  if (
    typeof value !== 'string' ||
    !/^(?:[0-9a-f]{2})+$/i.test(value) ||
    (expectedLength !== undefined && value.length !== expectedLength * 2)
  ) {
    return null;
  }
  return Buffer.from(value, 'hex');
}

function createSigningKeyPair(seedHex) {
  if (!seedHex) return nacl.sign.keyPair();
  const seed = hexBytes(seedHex, nacl.sign.seedLength);
  if (!seed) throw new Error('BACKEND_SIGNING_SEED_HEX must be 32-byte hex.');
  return nacl.sign.keyPair.fromSeed(new Uint8Array(seed));
}

function verifySignedPacket(packet) {
  if (!packet || typeof packet !== 'object' || Array.isArray(packet)) return false;
  const publicKey = hexBytes(packet.public_key, nacl.sign.publicKeyLength);
  const signature = hexBytes(packet.signature, nacl.sign.signatureLength);
  if (
    !publicKey ||
    !signature ||
    !packet.payload ||
    typeof packet.payload !== 'object' ||
    Array.isArray(packet.payload)
  ) {
    return false;
  }
  return nacl.sign.detached.verify(
    new Uint8Array(Buffer.from(canonicalJson(packet.payload), 'utf8')),
    new Uint8Array(signature),
    new Uint8Array(publicKey),
  );
}

function validateSos(packet) {
  if (!verifySignedPacket(packet)) return 'invalid signature';
  const { payload } = packet;
  if (
    payload.type !== 'SOS' ||
    typeof payload.packet_id !== 'string' ||
    payload.packet_id.length < 1 ||
    payload.packet_id.length > 128 ||
    !CATEGORIES.has(payload.category) ||
    !Number.isInteger(payload.severity) ||
    payload.severity < 1 ||
    payload.severity > 10 ||
    !Number.isInteger(payload.headcount) ||
    payload.headcount < 1 ||
    payload.headcount > 10000 ||
    typeof payload.origin_node_id !== 'string' ||
    payload.origin_node_id.length > 128
  ) {
    return 'invalid SOS payload';
  }
  if (
    packet.ttl !== undefined &&
    (!Number.isInteger(packet.ttl) || packet.ttl < 0 || packet.ttl > 10)
  ) {
    return 'invalid packet TTL';
  }
  if (
    packet.hop_chain !== undefined &&
    (!Array.isArray(packet.hop_chain) ||
      packet.hop_chain.length > MAX_HOP_COUNT ||
      packet.hop_chain.some(
        (nodeId) => typeof nodeId !== 'string' || nodeId.length > 128,
      ))
  ) {
    return 'invalid hop chain';
  }
  const { latitude, longitude } = payload;
  const hasLatitude = latitude !== null && latitude !== undefined;
  const hasLongitude = longitude !== null && longitude !== undefined;
  if (hasLatitude !== hasLongitude) return 'incomplete location';
  if (
    hasLatitude &&
    (!Number.isFinite(latitude) ||
      latitude < -90 ||
      latitude > 90 ||
      !Number.isFinite(longitude) ||
      longitude < -180 ||
      longitude > 180)
  ) {
    return 'invalid location';
  }
  return null;
}

function haversineMeters(first, second) {
  const radians = (degrees) => (degrees * Math.PI) / 180;
  const latitudeDelta = radians(second.latitude - first.latitude);
  const longitudeDelta = radians(second.longitude - first.longitude);
  const latitudeA = radians(first.latitude);
  const latitudeB = radians(second.latitude);
  const a =
    Math.sin(latitudeDelta / 2) ** 2 +
    Math.cos(latitudeA) *
      Math.cos(latitudeB) *
      Math.sin(longitudeDelta / 2) ** 2;
  return 6371000 * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

function packetLocation(packet) {
  const { latitude, longitude } = packet.payload;
  if (!Number.isFinite(latitude) || !Number.isFinite(longitude)) return null;
  return { latitude, longitude };
}

function createGateway({ signingSeedHex = process.env.BACKEND_SIGNING_SEED_HEX } = {}) {
  const keyPair = createSigningKeyPair(signingSeedHex);
  const app = express();
  const server = require('node:http').createServer(app);
  const webSocketServer = new WebSocketServer({ server });
  const packets = new Map();
  const clusters = new Map();
  const dispatchQueues = new Map();
  const wsClients = new Set();
  const backendPublicKey = Buffer.from(keyPair.publicKey).toString('hex');

  app.use(cors());
  app.use(express.json({ limit: '2mb' }));

  function clusterList() {
    return [...clusters.values()].sort(
      (first, second) =>
        second.maxSeverity - first.maxSeverity ||
        second.updatedAt.localeCompare(first.updatedAt),
    );
  }

  function broadcast(message) {
    const data = JSON.stringify(message);
    for (const client of wsClients) {
      if (client.readyState === 1) client.send(data);
    }
  }

  function addToCluster(packet) {
    const location = packetLocation(packet);
    if (!location) return null;
    let cluster;
    let nearestDistance = Infinity;
    for (const candidate of clusters.values()) {
      const distance = haversineMeters(candidate, location);
      if (distance <= CLUSTER_RADIUS_METERS && distance < nearestDistance) {
        cluster = candidate;
        nearestDistance = distance;
      }
    }

    const payload = packet.payload;
    const now = new Date().toISOString();
    if (!cluster) {
      cluster = {
        incidentId: crypto.randomUUID(),
        latitude: location.latitude,
        longitude: location.longitude,
        headcount: 0,
        maxSeverity: 0,
        category: payload.category,
        packets: [],
        hopPaths: [],
        transcripts: [],
        batteryPct: payload.battery_pct ?? null,
        estimatedFloor: payload.estimated_floor ?? null,
        createdAt: now,
        updatedAt: now,
      };
      clusters.set(cluster.incidentId, cluster);
    }

    const priorCount = cluster.packets.length;
    cluster.latitude =
      (cluster.latitude * priorCount + location.latitude) / (priorCount + 1);
    cluster.longitude =
      (cluster.longitude * priorCount + location.longitude) / (priorCount + 1);
    const severityIncreased = payload.severity > cluster.maxSeverity;
    cluster.headcount += payload.headcount;
    cluster.maxSeverity = Math.max(cluster.maxSeverity, payload.severity);
    if (severityIncreased || priorCount === 0) {
      cluster.category = payload.category;
    }
    cluster.batteryPct = payload.battery_pct ?? cluster.batteryPct;
    cluster.estimatedFloor = payload.estimated_floor ?? cluster.estimatedFloor;
    cluster.updatedAt = now;
    cluster.packets.push({
      packetId: payload.packet_id,
      originNodeId: payload.origin_node_id,
      hopChain: packet.hop_chain,
      hopLocations: packet.hop_locations,
      severity: payload.severity,
      headcount: payload.headcount,
      transcript: payload.transcript ?? '',
      batteryPct: payload.battery_pct ?? null,
      estimatedFloor: payload.estimated_floor ?? null,
      location,
    });
    if (typeof payload.transcript === 'string' && payload.transcript.trim()) {
      cluster.transcripts.push(payload.transcript);
    }
    if (Array.isArray(packet.hop_locations)) {
      const points = packet.hop_locations.filter(
        (point) =>
          point &&
          Number.isFinite(point.latitude) &&
          Number.isFinite(point.longitude),
      );
      if (points.length > 0) {
        cluster.hopPaths.push({
          packetId: payload.packet_id,
          points: points.map(({ node_id, latitude, longitude }) => ({
            nodeId: node_id,
            latitude,
            longitude,
          })),
        });
      }
    }
    return cluster;
  }

  app.get('/api/mesh/health', (_request, response) => {
    response.json({
      status: 'ok',
      publicKey: backendPublicKey,
      clusterCount: clusters.size,
    });
  });

  app.get('/api/mesh/clusters', (_request, response) => {
    response.json({ clusters: clusterList() });
  });

  app.post('/api/mesh/sync', (request, response) => {
    const { nodeId, packets: batch } = request.body ?? {};
    if (
      typeof nodeId !== 'string' ||
      nodeId.length < 1 ||
      nodeId.length > 128 ||
      !Array.isArray(batch) ||
      batch.length > MAX_BATCH_SIZE
    ) {
      return response.status(400).json({
        error: 'nodeId and a packet batch of at most 100 are required.',
      });
    }

    const accepted = [];
    for (const packet of batch) {
      const validationError = validateSos(packet);
      if (validationError) {
        return response.status(400).json({ error: validationError });
      }
      const packetId = packet.payload.packet_id;
      if (packets.has(packetId)) continue;

      const chain = Array.isArray(packet.hop_chain)
        ? [...packet.hop_chain]
        : [packet.payload.origin_node_id];
      if (chain.includes(nodeId) && chain[chain.length - 1] !== nodeId) {
        return response.status(400).json({ error: 'route loops through gateway' });
      }
      if (chain[chain.length - 1] !== nodeId) chain.push(nodeId);
      if (chain.length > MAX_HOP_COUNT) {
        return response.status(400).json({ error: 'hop limit exceeded' });
      }

      const stored = { ...packet, hop_chain: chain };
      packets.set(packetId, stored);
      accepted.push(packetId);
      addToCluster(stored);
    }

    const dispatches = dispatchQueues.get(nodeId) ?? [];
    const result = {
      accepted: accepted.length,
      acceptedIds: accepted,
      clusters: clusterList(),
      dispatches,
    };
    if (accepted.length > 0) broadcast({ type: 'clusters', clusters: result.clusters });
    return response.json(result);
  });

  app.get('/api/mesh/dispatches', (request, response) => {
    const { nodeId } = request.query;
    if (typeof nodeId !== 'string' || nodeId.length === 0) {
      return response.status(400).json({ error: 'nodeId is required.' });
    }
    return response.json({ dispatches: dispatchQueues.get(nodeId) ?? [] });
  });

  app.post('/api/mesh/dispatch', (request, response) => {
    const { clusterId, responderUnitId, etaMinutes } = request.body ?? {};
    const cluster = clusters.get(clusterId);
    if (
      !cluster ||
      typeof responderUnitId !== 'string' ||
      responderUnitId.trim().length === 0 ||
      responderUnitId.length > 128 ||
      !Number.isInteger(etaMinutes) ||
      etaMinutes < 0 ||
      etaMinutes > 1440
    ) {
      return response.status(400).json({
        error: 'A valid clusterId, responderUnitId, and ETA (0-1440 min) are required.',
      });
    }

    const acknowledgements = [];
    for (const reference of cluster.packets) {
      const original = packets.get(reference.packetId);
      if (!original) continue;
      const route = [...(original.hop_chain ?? [])].reverse();
      const payload = {
        packet_id: crypto.randomUUID(),
        type: 'RESCUE_DISPATCHED',
        incident_id: cluster.incidentId,
        target_node_id: route[route.length - 1] ?? reference.originNodeId,
        reverse_route: route,
        responder_unit_id: responderUnitId.trim(),
        eta_minutes: etaMinutes,
        created_at: new Date().toISOString(),
      };
      const signature = nacl.sign.detached(
        new Uint8Array(Buffer.from(canonicalJson(payload), 'utf8')),
        keyPair.secretKey,
      );
      const acknowledgement = {
        payload,
        public_key: backendPublicKey,
        signature: Buffer.from(signature).toString('hex'),
      };
      const gatewayNodeId = route[0];
      if (gatewayNodeId) {
        const queue = dispatchQueues.get(gatewayNodeId) ?? [];
        queue.push(acknowledgement);
        dispatchQueues.set(gatewayNodeId, queue);
      }
      acknowledgements.push(acknowledgement);
    }

    const update = {
      type: 'dispatch',
      incidentId: cluster.incidentId,
      responderUnitId: responderUnitId.trim(),
      etaMinutes,
    };
    broadcast(update);
    return response.status(201).json({
      ...update,
      publicKey: backendPublicKey,
      acknowledgements,
    });
  });

  webSocketServer.on('connection', (socket) => {
    wsClients.add(socket);
    socket.send(JSON.stringify({ type: 'clusters', clusters: clusterList() }));
    socket.on('close', () => wsClients.delete(socket));
  });

  return {
    app,
    server,
    webSocketServer,
    clusters,
    packets,
    dispatchQueues,
    backendPublicKey,
  };
}

if (require.main === module) {
  const { server, backendPublicKey } = createGateway();
  const port = Number(process.env.PORT ?? 4000);
  server.listen(port, '0.0.0.0', () => {
    console.log(`MeshSOS gateway listening on port ${port}`);
    console.log(`Backend signing public key: ${backendPublicKey}`);
  });
}

module.exports = {
  canonicalJson,
  createGateway,
  haversineMeters,
  verifySignedPacket,
};
