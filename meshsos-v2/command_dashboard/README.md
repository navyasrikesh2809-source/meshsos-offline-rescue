# MeshSOS web interfaces

The Next.js application lives in `meshsos-v2/command_dashboard`. Start the existing dashboard and the new landing, SOS, and gateway routes with:

```bash
cd meshsos-v2/command_dashboard
npm install
npm run dev
```

Routes:
- `/` — project landing page
- `/sos` — emergency request interface
- `/dashboard` — existing live rescue command dashboard
- `/gateway` — gateway operations view

To use the gateway-backed views, start the existing Express gateway in a second terminal:

```bash
cd meshsos-v2/backend_gateway
npm install
npm start
```

The web SOS page is an honest interface prototype: it does not transmit or persist emergency requests because the existing backend accepts signed mobile packets at `/api/mesh/sync` and has no unsigned web SOS endpoint. Use the Android app for actual offline mesh packet creation and delivery. The gateway interface uses the existing health, incident, and WebSocket APIs; unavailable counters and server audit history are labeled as unavailable rather than inferred. Set `NEXT_PUBLIC_GATEWAY_URL` at build/runtime if the gateway is not at `http://localhost:4000`.
