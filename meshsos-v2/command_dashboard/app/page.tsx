"use client";

import dynamic from "next/dynamic";
import {
  Activity,
  AlertTriangle,
  Battery,
  Clock3,
  MapPin,
  Radio,
  Send,
  Users,
} from "lucide-react";
import { useCallback, useEffect, useMemo, useState } from "react";

type HopPoint = {
  nodeId: string;
  latitude: number;
  longitude: number;
};

type IncidentPacket = {
  packetId: string;
  originNodeId: string;
  hopChain: string[];
  hopLocations?: HopPoint[];
  severity: number;
  headcount: number;
  transcript: string;
  batteryPct: number | null;
  estimatedFloor: number | null;
  location: { latitude: number; longitude: number };
};

type Incident = {
  incidentId: string;
  latitude: number;
  longitude: number;
  headcount: number;
  maxSeverity: number;
  category: string;
  packets: IncidentPacket[];
  hopPaths: { packetId: string; points: HopPoint[] }[];
  transcripts: string[];
  batteryPct: number | null;
  estimatedFloor: number | null;
  createdAt: string;
  updatedAt: string;
};

const IncidentMap = dynamic(() => import("../components/IncidentMap"), {
  ssr: false,
  loading: () => (
    <div className="map-loading">
      <MapPin size={20} />
      Loading incident map…
    </div>
  ),
});

const gatewayUrl =
  process.env.NEXT_PUBLIC_GATEWAY_URL ?? "http://localhost:4000";

function severityClass(incident: Incident) {
  if (incident.category === "RESOURCE") return "resource";
  if (incident.maxSeverity >= 9) return "critical";
  if (incident.maxSeverity >= 6) return "high";
  return "normal";
}

function formatTime(value: string) {
  return new Intl.DateTimeFormat(undefined, {
    hour: "2-digit",
    minute: "2-digit",
  }).format(new Date(value));
}

export default function Home() {
  const [clusters, setClusters] = useState<Incident[]>([]);
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [connected, setConnected] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [dispatching, setDispatching] = useState(false);
  const [responderUnit, setResponderUnit] = useState("RESCUE-01");
  const [etaMinutes, setEtaMinutes] = useState(12);
  const [dispatchNotice, setDispatchNotice] = useState<string | null>(null);

  const selected = useMemo(
    () => clusters.find((cluster) => cluster.incidentId === selectedId) ?? null,
    [clusters, selectedId],
  );
  const totalVictims = useMemo(
    () => clusters.reduce((total, cluster) => total + cluster.headcount, 0),
    [clusters],
  );

  const refreshClusters = useCallback(async () => {
    try {
      const response = await fetch(`${gatewayUrl}/api/mesh/clusters`, {
        cache: "no-store",
      });
      if (!response.ok) throw new Error(`Gateway returned ${response.status}`);
      const body = (await response.json()) as { clusters: Incident[] };
      setClusters(body.clusters);
      setError(null);
      setSelectedId((current) =>
        current && body.clusters.some((item) => item.incidentId === current)
          ? current
          : (body.clusters[0]?.incidentId ?? null),
      );
    } catch (reason) {
      setError(
        reason instanceof Error ? reason.message : "Gateway connection failed",
      );
    }
  }, []);

  useEffect(() => {
    const initialRefresh = window.setTimeout(() => void refreshClusters(), 0);
    const poll = window.setInterval(() => void refreshClusters(), 6000);
    let disposed = false;
    let reconnectTimer: number | undefined;
    let socket: WebSocket;

    const connect = () => {
      if (disposed) return;
      const socketUrl = gatewayUrl.replace(/^http/, "ws");
      socket = new WebSocket(socketUrl);
      socket.onopen = () => setConnected(true);
      socket.onmessage = (event) => {
        try {
          const message = JSON.parse(event.data as string) as {
            type: string;
            clusters?: Incident[];
            incidentId?: string;
            responderUnitId?: string;
            etaMinutes?: number;
          };
          if (message.type === "clusters" && message.clusters) {
            setClusters(message.clusters);
            setSelectedId((current) => current ?? message.clusters?.[0]?.incidentId ?? null);
          } else if (message.type === "dispatch") {
            setDispatchNotice(
              `${message.responderUnitId} dispatched · ETA ${message.etaMinutes} min`,
            );
            void refreshClusters();
          }
        } catch {
          setError("Received an invalid live update from the gateway.");
        }
      };
      socket.onclose = () => {
        setConnected(false);
        if (!disposed) reconnectTimer = window.setTimeout(connect, 2000);
      };
      socket.onerror = () => setConnected(false);
    };

    connect();
    return () => {
      disposed = true;
      window.clearTimeout(initialRefresh);
      window.clearInterval(poll);
      if (reconnectTimer !== undefined) window.clearTimeout(reconnectTimer);
      socket?.close();
    };
  }, [refreshClusters]);

  const dispatchSelected = async () => {
    if (!selected) return;
    setDispatching(true);
    setDispatchNotice(null);
    try {
      const response = await fetch(`${gatewayUrl}/api/mesh/dispatch`, {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({
          clusterId: selected.incidentId,
          responderUnitId: responderUnit,
          etaMinutes,
        }),
      });
      const body = (await response.json()) as {
        error?: string;
        responderUnitId?: string;
        etaMinutes?: number;
        acknowledgements?: unknown[];
      };
      if (!response.ok) throw new Error(body.error ?? "Dispatch was rejected.");
      setDispatchNotice(
        `${body.responderUnitId} dispatched · ETA ${body.etaMinutes} min · ${
          body.acknowledgements?.length ?? 0
        } offline ACK(s) queued`,
      );
      await refreshClusters();
    } catch (reason) {
      setError(
        reason instanceof Error ? reason.message : "Unable to dispatch unit",
      );
    } finally {
      setDispatching(false);
    }
  };

  return (
    <main className="command-shell">
      <aside className="command-sidebar">
        <header className="brand-row">
          <div className="brand-mark">
            <Radio size={21} />
          </div>
          <div>
            <p className="brand-name">MeshSOS</p>
            <p className="brand-subtitle">TACTICAL RESCUE NETWORK</p>
          </div>
          <div className={`live-indicator ${connected ? "is-live" : ""}`}>
            <span />
            {connected ? "LIVE" : "RECONNECTING"}
          </div>
        </header>

        <section className="summary-grid" aria-label="Incident summary">
          <div className="summary-card">
            <Users size={17} />
            <strong>{totalVictims}</strong>
            <span>PEOPLE AT RISK</span>
          </div>
          <div className="summary-card">
            <AlertTriangle size={17} />
            <strong>{clusters.length}</strong>
            <span>ACTIVE CLUSTERS</span>
          </div>
        </section>

        <div className="section-heading">
          <div>
            <span className="eyebrow">LIVE SITUATION</span>
            <h1>Incident clusters</h1>
          </div>
          <span className="cluster-count">{clusters.length.toString().padStart(2, "0")}</span>
        </div>

        {error && <div className="error-banner">{error}</div>}

        <div className="incident-list">
          {clusters.length === 0 ? (
            <div className="empty-state">
              <Activity size={25} />
              <strong>Listening for SOS beacons</strong>
              <span>Verified packets will appear here as gateway nodes sync.</span>
            </div>
          ) : (
            clusters.map((incident) => (
              <button
                className={`incident-row ${
                  selectedId === incident.incidentId ? "selected" : ""
                }`}
                key={incident.incidentId}
                onClick={() => setSelectedId(incident.incidentId)}
                type="button"
              >
                <span className={`severity-dot ${severityClass(incident)}`} />
                <span className="incident-copy">
                  <span className="incident-title">
                    {incident.category} · {incident.maxSeverity}/10
                  </span>
                  <span className="incident-meta">
                    <Users size={13} /> {incident.headcount} people
                    <Clock3 size={13} /> {formatTime(incident.updatedAt)}
                  </span>
                </span>
                <span className="incident-arrow">›</span>
              </button>
            ))
          )}
        </div>

        {selected && (
          <section className="dispatch-panel">
            <div className="section-heading compact">
              <div>
                <span className="eyebrow">SELECTED INCIDENT</span>
                <h2>Rescue dispatch</h2>
              </div>
              <span className={`severity-pill ${severityClass(selected)}`}>
                {severityClass(selected).toUpperCase()}
              </span>
            </div>
            <div className="detail-grid">
              <div className="detail-item">
                <Users size={15} />
                <span>{selected.headcount} victims</span>
              </div>
              <div className="detail-item">
                <Battery size={15} />
                <span>
                  {selected.batteryPct === null
                    ? "Battery unavailable"
                    : `${selected.batteryPct}% battery`}
                </span>
              </div>
              <div className="detail-item">
                <MapPin size={15} />
                <span>
                  {selected.estimatedFloor === null
                    ? "Floor unknown"
                    : `Approx. floor ${selected.estimatedFloor}`}
                </span>
              </div>
              <div className="detail-item">
                <Radio size={15} />
                <span>
                  {selected.packets[0]?.hopChain?.join(" → ") ?? "Route pending"}
                </span>
              </div>
            </div>
            <blockquote className="transcript">
              “
              {selected.transcripts.at(-1) ??
                "No voice transcript attached to this incident."}
              ”
            </blockquote>
            {dispatchNotice && <div className="dispatch-notice">{dispatchNotice}</div>}
            <label className="field-label" htmlFor="responder">
              RESPONDER UNIT
            </label>
            <input
              id="responder"
              className="dispatch-input"
              value={responderUnit}
              onChange={(event) => setResponderUnit(event.target.value)}
              maxLength={128}
            />
            <label className="field-label" htmlFor="eta">
              ESTIMATED ARRIVAL · MINUTES
            </label>
            <input
              id="eta"
              className="dispatch-input"
              type="number"
              min={0}
              max={1440}
              value={etaMinutes}
              onChange={(event) => setEtaMinutes(Number(event.target.value))}
            />
            <button
              className="dispatch-button"
              disabled={dispatching || !responderUnit.trim()}
              onClick={() => void dispatchSelected()}
              type="button"
            >
              <Send size={17} />
              {dispatching ? "QUEUING DISPATCH…" : "DISPATCH RESCUE UNIT"}
            </button>
            <p className="ack-caption">
              Signed ACK queued for reverse-path delivery to each originating phone.
            </p>
          </section>
        )}

        <footer className="sidebar-footer">
          <span className="status-light" />
          Mesh gateway operational
          <span className="footer-version">v2.0</span>
        </footer>
      </aside>

      <section className="map-stage" aria-label="Incident map">
        <div className="map-topbar">
          <div>
            <span className="eyebrow">FIELD OPERATIONS</span>
            <strong>Geospatial response map</strong>
          </div>
          <div className="map-legend">
            <span><i className="critical" /> CRITICAL</span>
            <span><i className="high" /> HIGH</span>
            <span><i className="resource" /> RESOURCE</span>
          </div>
        </div>
        <IncidentMap
          clusters={clusters}
          selectedId={selectedId}
          onSelect={setSelectedId}
        />
        <div className="map-status">
          <span className="status-light" />
          {connected ? "LIVE TELEMETRY" : "RECONNECTING TO GATEWAY"}
          <span>·</span>
          {clusters.length} mapped incident{clusters.length === 1 ? "" : "s"}
        </div>
      </section>
    </main>
  );
}
