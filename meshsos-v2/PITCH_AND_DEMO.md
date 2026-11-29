# MeshSOS v2.0 — Pitch & Stage Demo

> **Prototype notice:** MeshSOS is a hackathon prototype, not a certified
> emergency service. Do not rely on it as a substitute for emergency numbers,
> public-safety radio, or tested disaster-response procedures.

## 3-minute pitch script

### Hook (0:00–0:25)

“When a disaster takes down cell towers and power, the people who need help most
can become invisible. MeshSOS gives nearby phones a way to carry an SOS until
one of them finds a path to a rescue command post.”

### Problem (0:25–0:55)

“A trapped person may have no signal, little battery, and no way to explain
where they are. A normal app that depends on a cloud connection fails exactly
when the network fails. Rescue teams also need to know whether several alerts
are one incident, how urgent they are, and whether a responder has been sent.”

### Architecture deep-dive (0:55–1:40)

“MeshSOS signs each SOS on the phone with an Ed25519 identity, then keeps it in
a local SQLite queue. Nearby Connections carries packets over Bluetooth and
Wi-Fi Direct without internet. Relays append a bounded hop trail and TTL; a
Bloom filter makes duplicate checks cheap, with SQLite as the authoritative
check so a Bloom false positive cannot silently drop a new emergency.

“When a phone reaches the gateway, it synchronizes queued packets over HTTP.
The gateway verifies packet integrity, deduplicates IDs, and groups GPS points
within 50 meters using the Haversine distance. A WebSocket streams the resulting
clusters to the command dashboard. A dispatcher can issue a signed
`RESCUE_DISPATCHED` acknowledgement, which is queued for delivery back along
the recorded reverse route.”

### Live demo walkthrough (1:40–2:35)

“I’ll first show the OLED-black beacon screen and nearby peer count. I’ll report
that two people are trapped; the phone extracts a category, severity, and
headcount locally, and adds available GPS, battery, and an indicative floor
estimate. I’ll put the phones offline, relay the signed packet across a second
phone, then bring a gateway online and show the cluster appear on the map. I’ll
dispatch a responder and show the acknowledgement travel back to the origin.
If the room has no multi-phone radio setup, the clearly labeled stage simulator
demonstrates the route and simulated confirmation instead.”

### Impact (2:35–3:00)

“MeshSOS is a practical starting point for resilient last-mile reporting: it
keeps urgent information moving when infrastructure is intermittent, gives
commanders a shared incident picture, and closes the loop with an acknowledgement
that can reach the original sender. The next step is field testing with
responders, security review, and integration with trusted dispatch systems.”

## Step-by-step stage demo checklist

### Before doors open

1. Start the gateway in one terminal:

   ```powershell
   cd meshsos-v2\backend_gateway
   $env:BACKEND_SIGNING_SEED_HEX = (node -e "process.stdout.write(require('node:crypto').randomBytes(32).toString('hex'))")
   npm.cmd start
   ```

   Keep this seed for the entire demo session. Copy the printed backend public
   key; never put the seed in the app or source control.
2. Start the dashboard in another terminal. Use `localhost` when it runs on the
   same computer as the gateway; for a phone, set `NEXT_PUBLIC_GATEWAY_URL` to
   the gateway computer's reachable LAN address before starting Next.js.

   ```powershell
   cd meshsos-v2\command_dashboard
   $env:NEXT_PUBLIC_GATEWAY_URL = 'http://localhost:4000'
   npm.cmd run dev
   ```
3. Build/run the Android phone app with the same gateway URL and printed public
   key. For an emulator, the default gateway URL `http://10.0.2.2:4000` reaches
   the host computer. For physical phones, use the computer's LAN IP and ensure
   the firewall permits port 4000.

   ```powershell
   cd meshsos-v2\mobile_app
   flutter run --dart-define=BACKEND_URL=http://10.0.2.2:4000 --dart-define=BACKEND_PUBLIC_KEY=PASTE_PRINTED_PUBLIC_KEY
   ```
4. Grant Nearby Devices/Bluetooth, location, and microphone permissions. For
   offline voice recognition, install an on-device speech language pack before
   disconnecting from the internet; availability varies by phone. Keep the
   MeshSOS app in the foreground during the relay demo; this scaffold does not
   include a background service.

### On stage

1. **Airplane-mode setup:** turn Airplane mode on, then manually turn Bluetooth
   and Wi-Fi back on if the device allows it. Keep Nearby Devices and Location
   enabled. Airplane mode alone can disable radios needed by the mesh.
2. **Voice triage:** tap **Voice triage**, say “Two people trapped, one injured
   and bleeding,” then tap **Stop and send triage**. Confirm the local category,
   severity, headcount, transcript, and available sensor readings.
3. **Multi-hop relay:** with two or more Android phones nearby, confirm peer
   discovery, send an SOS from the origin phone, and watch the relay hop log.
   Bring the gateway phone back online to sync it to the dashboard. For a
   presentation without multiple phones, long-press the MeshSOS title, enable
   the explicitly labeled Stage Demo Simulator, and press **Simulate multi-hop
   + ACK**. Its green confirmation is a simulation, not a backend dispatch.
4. **Reverse ACK:** in a real connected setup, select the live incident in the
   dashboard, enter a responder unit and ETA, then press **Dispatch Rescue
   Unit**. The gateway queues signed acknowledgements for the packet's reverse
   routes; the phone displays **VERIFIED ACK** only when the configured backend
   public key matches. Reconnect offline relays as needed.
5. **Fallback:** if radios, GPS, or offline speech models are unavailable, use
   the stage simulator for the route visual and explain that sensor and
   multi-phone validation requires compatible hardware.

## Top 5 judge Q&A

### 1. How does MeshSOS manage battery life?

The interface uses an OLED-black theme, and the packet queue avoids continuous
cloud polling when the gateway is unreachable. Nearby discovery and radio use
still consume power; the current prototype does not implement a certified
low-power schedule or guarantee runtime. Production work should benchmark
real devices and use adaptive discovery intervals, duty cycling, and
responder-approved battery policies.

### 2. How do you prevent a broadcast storm?

Every packet has a UUID and a TTL capped at 10. The in-memory Bloom filter
provides a fast membership hint, but a SQLite lookup decides whether an ID was
actually seen, avoiding dropped packets from Bloom false positives. Relays
append their node ID and skip routes that already contain themselves. These
controls bound duplicate forwarding; a production mesh also needs rate limits,
queue expiry, congestion control, and adversarial-load testing.

### 3. How do you address security and spoofing?

Ed25519 signatures detect payload modification, and dispatch acknowledgements
are verified against a backend public key pinned at app build time. A signature
proves that a packet was signed by the key it carries; because this prototype
has no responder/user enrollment or trusted sender-key registry, it does **not**
prove that a newly seen SOS identity is a known person. Production deployment
needs authenticated key provisioning/rotation, replay controls, encrypted
transport, durable backend key management, and independent security review.
The demo HTTP endpoint and locally stored app identity are not production
security controls.

### 4. Does it work on iOS as well as Android?

This scaffold is Android-only and targets Nearby Connections on Android.
iOS needs a separately implemented and tested transport, permission flow,
background-execution design, and Apple-platform networking constraints.
Bluetooth/Wi-Fi APIs and background behavior are not interchangeable, so
cross-platform support is a future engineering and field-validation task.

### 5. How does it scale beyond a demo?

The prototype has an in-memory gateway store and a single WebSocket process.
The next step is durable incident/packet storage, authenticated gateway
registration, idempotent dispatch queues, bounded retention, regional
partitioning, and horizontally scalable event delivery. Clustering currently
compares each new report with the current in-memory clusters; a spatial index
such as an R-tree/geohash partition is appropriate at larger volume. No
production throughput or availability target has been validated.
