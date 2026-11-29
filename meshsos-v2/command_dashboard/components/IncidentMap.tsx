"use client";

import L from "leaflet";
import {
  CircleMarker,
  MapContainer,
  Marker,
  Polyline,
  TileLayer,
  Tooltip,
  useMap,
} from "react-leaflet";
import { useEffect } from "react";

type HopPoint = {
  nodeId: string;
  latitude: number;
  longitude: number;
};

type Incident = {
  incidentId: string;
  latitude: number;
  longitude: number;
  headcount: number;
  maxSeverity: number;
  category: string;
  packets: { packetId: string }[];
  hopPaths: { packetId: string; points: HopPoint[] }[];
};

type Props = {
  clusters: Incident[];
  selectedId: string | null;
  onSelect: (id: string) => void;
};

function colorFor(incident: Incident) {
  if (incident.category === "RESOURCE") return "#48a9ff";
  if (incident.maxSeverity >= 9) return "#ff4d57";
  if (incident.maxSeverity >= 6) return "#ff9d42";
  return "#7fd8b5";
}

function mapIcon(incident: Incident) {
  const color =
    incident.category === "RESOURCE"
      ? "resource"
      : incident.maxSeverity >= 9
        ? "critical"
        : incident.maxSeverity >= 6
          ? "high"
          : "normal";
  return L.divIcon({
    className: "incident-marker",
    html: `<div class="marker-pulse ${color}"><span></span></div>`,
    iconSize: [28, 28],
    iconAnchor: [14, 14],
  });
}

function FocusSelected({
  incidents,
  selectedId,
}: {
  incidents: Incident[];
  selectedId: string | null;
}) {
  const map = useMap();
  useEffect(() => {
    const selected = incidents.find((incident) => incident.incidentId === selectedId);
    if (selected) {
      map.flyTo([selected.latitude, selected.longitude], Math.max(map.getZoom(), 14), {
        duration: 0.7,
      });
    }
  }, [incidents, map, selectedId]);
  return null;
}

export default function IncidentMap({
  clusters,
  selectedId,
  onSelect,
}: Props) {
  const selected = clusters.find((item) => item.incidentId === selectedId);
  const center: [number, number] = selected
    ? [selected.latitude, selected.longitude]
    : clusters.length > 0
      ? [clusters[0].latitude, clusters[0].longitude]
      : [37.7749, -122.4194];

  return (
    <MapContainer
      center={center}
      zoom={clusters.length ? 13 : 11}
      scrollWheelZoom
      className="incident-map"
    >
      <TileLayer
        attribution='&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>'
        url="https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png"
      />
      <FocusSelected incidents={clusters} selectedId={selectedId} />
      {clusters.flatMap((incident) =>
        incident.hopPaths
          .filter((path) => path.points.length > 1)
          .map((path) => (
            <Polyline
              key={`${incident.incidentId}-${path.packetId}`}
              positions={path.points.map(
                (point) => [point.latitude, point.longitude] as [number, number],
              )}
              pathOptions={{
                color: colorFor(incident),
                dashArray: "7 8",
                opacity: 0.8,
                weight: 3,
              }}
            >
              <Tooltip sticky>
                {path.points.map((point) => point.nodeId).join(" → ")}
              </Tooltip>
            </Polyline>
          )),
      )}
      {clusters.map((incident) => (
        <CircleMarker
          key={`${incident.incidentId}-radius`}
          center={[incident.latitude, incident.longitude]}
          radius={Math.min(12 + incident.headcount * 1.5, 28)}
          pathOptions={{
            color: colorFor(incident),
            fillColor: colorFor(incident),
            fillOpacity: 0.1,
            weight: selectedId === incident.incidentId ? 2 : 1,
          }}
        />
      ))}
      {clusters.map((incident) => (
        <Marker
          key={incident.incidentId}
          position={[incident.latitude, incident.longitude]}
          icon={mapIcon(incident)}
          eventHandlers={{ click: () => onSelect(incident.incidentId) }}
        >
          <Tooltip>
            {incident.category} · {incident.headcount} people · severity{" "}
            {incident.maxSeverity}
          </Tooltip>
        </Marker>
      ))}
    </MapContainer>
  );
}
