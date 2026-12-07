import Link from "next/link";
import { ArrowDown, ArrowRight, Bluetooth, Check, ChevronRight, Fingerprint, HeartPulse, MapPin, Radio, ShieldCheck, Signal, Siren, Wifi, Waves } from "lucide-react";
import styles from "./landing.module.css";

const steps = [
  { number: "01", title: "Someone sends an SOS", text: "A signed emergency packet captures the essentials: category, urgency, people needing help and any available location." },
  { number: "02", title: "Nearby devices relay it", text: "Nearby phones discover one another and pass packets across the local mesh—even without an internet connection." },
  { number: "03", title: "A gateway syncs when it can", text: "Queued packets travel to the gateway when connectivity is available, where signatures and packet data are verified." },
  { number: "04", title: "Responders coordinate", text: "Verified incidents appear in the rescue dashboard. Dispatch acknowledgements can travel back along the reverse route." },
];
const technologies = [
  { icon: Bluetooth, name: "Nearby Connections", detail: "Peer discovery and Wi-Fi P2P cluster transport" },
  { icon: Waves, name: "Delay-tolerant delivery", detail: "Persistent packet store, queued sync and hop limits" },
  { icon: Fingerprint, name: "Ed25519 signatures", detail: "Signed SOS packets and verified rescue acknowledgements" },
  { icon: Signal, name: "Bloom filter", detail: "Efficient duplicate checks for seen packet IDs" },
  { icon: HeartPulse, name: "On-device voice triage", detail: "Speech recognition, category and urgency extraction" },
  { icon: Radio, name: "Reverse-path ACKs", detail: "Signed dispatch acknowledgements routed back to a device" },
];
const features = [
  { icon: Radio, title: "Offline-first by design", text: "Create, sign and queue SOS packets locally; synchronization can wait until a gateway is reachable." },
  { icon: ShieldCheck, title: "Signed and verified", text: "Ed25519 signatures protect packet integrity and let the gateway reject invalid SOS payloads." },
  { icon: Waves, title: "Multi-hop relaying", text: "Nearby devices can carry packets onward with route tracking, hop limits and duplicate suppression." },
  { icon: MapPin, title: "Incident awareness", text: "The dashboard groups located reports and visualizes reported routes for responder context." },
  { icon: Siren, title: "Rescue coordination", text: "Operators can dispatch a responder unit and queue signed acknowledgements for reverse delivery." },
  { icon: Check, title: "Honest delivery state", text: "Queued, synced and acknowledged are different states. MeshSOS only reports what the system confirms." },
];

function NetworkArt() {
  return <div className={styles.networkArt} aria-label="Illustration of devices relaying an emergency signal through a mesh to a rescue gateway">
    <div className={styles.artOrb} /><div className={styles.artGrid} />
    <svg className={styles.connections} viewBox="0 0 600 470" aria-hidden="true">
      <path d="M104 285 220 165 330 242 465 126M220 165l54 188 56-111 135 84M104 285l170 68 191-227" />
      <path className={styles.signalPath} d="M104 285 220 165 330 242 465 126" />
      <circle cx="104" cy="285" r="3"/><circle cx="220" cy="165" r="3"/><circle cx="330" cy="242" r="3"/><circle cx="465" cy="126" r="3"/><circle cx="274" cy="353" r="3"/><circle cx="465" cy="326" r="3"/>
    </svg>
    <div className={`${styles.node} ${styles.nodePhone}`}><div className={styles.nodeIcon}><Siren size={23}/></div><b>SOS beacon</b><span>FIELD DEVICE</span></div>
    <div className={`${styles.node} ${styles.nodeRelay}`}><div className={styles.nodeIcon}><Radio size={22}/></div><b>Relay node</b><span>NEARBY DEVICE</span></div>
    <div className={`${styles.node} ${styles.nodeMesh}`}><div className={styles.nodeIcon}><Bluetooth size={22}/></div><b>Mesh link</b><span>LOCAL NETWORK</span></div>
    <div className={`${styles.node} ${styles.nodeGateway}`}><div className={`${styles.nodeIcon} ${styles.gatewayIcon}`}><Wifi size={23}/></div><b>Gateway</b><span>SYNC WHEN AVAILABLE</span></div>
    <div className={styles.artLabel}><span className={styles.pulseDot}/> NETWORK ROUTE <b>ACTIVE</b></div>
    <div className={styles.artCaption}><span>PACKET</span><strong>signed · queued · relayed</strong></div>
  </div>
}

export default function LandingPage() {
  return <main className={styles.page}>
    <header className={styles.nav}><Link href="/" className={styles.brand}><span className={styles.brandIcon}><Radio size={19}/></span>Mesh<span>SOS</span></Link><nav aria-label="Main navigation"><a href="#network">Network</a><a href="#technology">Technology</a><a href="#features">Capabilities</a></nav><div className={styles.navActions}><Link className={styles.textLink} href="/gateway">Gateway <ChevronRight size={14}/></Link><Link className={styles.navButton} href="/dashboard">Open dashboard <ArrowRight size={15}/></Link><Link className={styles.mobileSOS} href="/sos" aria-label="Open SOS">SOS</Link></div></header>
    <section className={styles.hero}>
      <div className={styles.heroCopy}><div className={styles.status}><span/> OFFLINE-FIRST RESCUE TECHNOLOGY</div><h1>When networks fail,<br/><em>rescue must continue.</em></h1><p className={styles.lede}>MeshSOS is an emergency communication system designed to move signed SOS messages between nearby devices and rescue teams—even when the wider network is unavailable.</p><div className={styles.heroActions}><a href="#network" className={styles.primary}>Explore the network <ArrowRight size={17}/></a><Link href="/dashboard" className={styles.secondary}>Open rescue dashboard <ChevronRight size={16}/></Link></div><div className={styles.heroNote}><ShieldCheck size={15}/> Built for offline resilience. Clear about what is—and isn’t—connected.</div></div>
      <NetworkArt/>
    </section>
    <div className={styles.ticker}><span>DESIGNED FOR DISCONNECTED MOMENTS</span><i/><span>LOCAL-FIRST</span><i/><span>SIGNED MESSAGES</span><i/><span>STORE · CARRY · FORWARD</span></div>
    <section className={styles.problem} id="network"><div className={styles.sectionIntro}><span className={styles.kicker}>THE COMMUNICATION GAP</span><h2>When the signal disappears,<br/><em>the need doesn’t.</em></h2><p>Disasters can disrupt the systems people rely on to ask for help and coordinate a response.</p></div><div className={styles.problemGrid}><article><span className={styles.problemNo}>01 / CONNECTIVITY</span><Signal/><h3>Cellular outages</h3><p>Damaged infrastructure or overloaded networks can leave people without a reliable way to reach help.</p></article><article><span className={styles.problemNo}>02 / RESPONSE</span><Radio/><h3>Delayed communication</h3><p>Critical details can be delayed when messages have no path beyond the person who sent them.</p></article><article><span className={styles.problemNo}>03 / COORDINATION</span><Waves/><h3>Disconnected teams</h3><p>Responders need timely, useful incident information to build a shared picture of what’s happening.</p></article><article><span className={styles.problemNo}>04 / LOCATION</span><MapPin/><h3>Hard to find people</h3><p>Location and situation details may be difficult to share when conventional communication fails.</p></article></div></section>
    <section className={styles.process}><div className={styles.sectionIntro}><span className={styles.kicker}>A MESSAGE FINDs A WAY</span><h2>From one signal<br/><em>to coordinated response.</em></h2><p>MeshSOS uses local device-to-device relaying and a gateway sync path to bridge the gap when connectivity returns.</p></div><div className={styles.steps}>{steps.map((step,i)=><article className={styles.step} key={step.number}><div className={styles.stepTop}><span>{step.number}</span>{i<steps.length-1&&<div className={styles.stepLine}/>}</div><h3>{step.title}</h3><p>{step.text}</p></article>)}</div></section>
    <section className={styles.tech} id="technology"><div className={styles.techIntro}><span className={styles.kicker}>THE SYSTEM UNDER THE SURFACE</span><h2>Purpose-built for<br/><em>unreliable networks.</em></h2><p>Capabilities below are reflected in this project’s mobile app and gateway implementation—not a promise of universal device compatibility.</p></div><div className={styles.techGrid}>{technologies.map(({icon:Icon,name,detail})=><article key={name}><span className={styles.techIcon}><Icon size={18}/></span><div><h3>{name}</h3><p>{detail}</p></div><ArrowRight size={14}/></article>)}</div><div className={styles.techFoot}><span className={styles.pulseDot}/> BLE / Wi-Fi P2P transport through Android Nearby Connections <span className={styles.techDivider}/><span>Web interfaces do not advertise mesh connectivity</span></div></section>
    <section className={styles.features} id="features"><div className={styles.featureHeader}><div><span className={styles.kicker}>BUILT AROUND THE SIGNAL</span><h2>Resilience in every<br/><em>part of the chain.</em></h2></div><p>From a locally queued packet to a verified dispatch acknowledgement, the system is designed to keep the message moving.</p></div><div className={styles.featureGrid}>{features.map(({icon:Icon,title,text},i)=><article key={title}><span className={styles.featureIndex}>0{i+1}</span><Icon size={21}/><h3>{title}</h3><p>{text}</p></article>)}</div></section>
    <section className={styles.finalCta}><div className={styles.ctaGlow}/><span className={styles.kicker}>KEEP THE SIGNAL MOVING</span><h2>Every signal could<br/><em>make a difference.</em></h2><p>Explore the system, or see how verified incidents are presented to rescue coordinators.</p><div><Link href="/sos" className={styles.primary}>Explore MeshSOS <ArrowRight size={16}/></Link><Link href="/dashboard" className={styles.ctaSecondary}>View dashboard <ChevronRight size={16}/></Link></div><small>For emergencies, contact local emergency services whenever possible.</small></section>
    <footer className={styles.footer}><div className={styles.footerTop}><div><Link href="/" className={styles.brand}><span className={styles.brandIcon}><Radio size={18}/></span>Mesh<span>SOS</span></Link><p>Offline-first emergency messaging<br/>for a world that can’t always stay connected.</p></div><div className={styles.footerLinks}><div><b>EXPLORE</b><a href="#network">How it works</a><a href="#technology">Technology</a><a href="#features">Capabilities</a></div><div><b>INTERFACES</b><Link href="/sos">Emergency SOS</Link><Link href="/dashboard">Rescue dashboard</Link><Link href="/gateway">Gateway operations</Link></div><div><b>TECHNOLOGY</b><span>Flutter · Next.js</span><span>Nearby Connections</span><span>Ed25519 · DTN</span></div></div></div><div className={styles.footerBottom}><span>MeshSOS · an offline-first rescue network project</span><span>Designed for resilience. Not a substitute for emergency services.</span></div></footer>
  </main>
}
