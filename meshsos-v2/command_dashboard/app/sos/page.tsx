"use client";

import Link from "next/link";
import { useRef, useState } from "react";
import { ArrowLeft, CheckCircle2, CircleHelp, MapPin, Radio, ShieldAlert, Siren } from "lucide-react";
import styles from "./sos.module.css";

const categories = ["Medical emergency", "Trapped / stranded", "Fire", "Accident", "Missing person", "Other emergency"];

export default function SosPage() {
  const [armed, setArmed] = useState(false);
  const [confirmed, setConfirmed] = useState(false);
  const [message, setMessage] = useState("");
  const [category, setCategory] = useState(categories[0]);
  const [people, setPeople] = useState("1");
  const [location, setLocation] = useState("");
  const [notice, setNotice] = useState("");
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);

  const startHold = () => {
    if (confirmed) return;
    setArmed(true);
    timer.current = setTimeout(() => { setConfirmed(true); setArmed(false); }, 1100);
  };
  const cancelHold = () => {
    if (timer.current) clearTimeout(timer.current);
    timer.current = null;
    setArmed(false);
  };
  const submit = (event: React.FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setNotice("This web interface cannot transmit SOS packets. Your information has not been sent. Use the MeshSOS mobile app to create a signed, offline-queued SOS; contact local emergency services whenever possible.");
  };

  return <main className={styles.screen}><header className={styles.header}><Link href="/" className={styles.brand}><span><Radio size={19}/></span>MeshSOS</Link><Link href="/" className={styles.back}><ArrowLeft size={15}/> Home</Link></header><div className={styles.container}>
    <div className={styles.topline}><span className={styles.indicator}/><span>EMERGENCY COMMUNICATION</span><span className={styles.topRight}>WEB INTERFACE · NOT A MESH DEVICE</span></div>
    <div className={styles.intro}><span className={styles.mark}><Siren size={20}/></span><h1>Help starts<br/><em>with a signal.</em></h1><p>Emergency communication, even when networks fail.</p></div>
    <section className={styles.actionPanel} aria-labelledby="sos-title"><div className={styles.panelTitle}><div><span className={styles.eyebrow}>EMERGENCY REQUEST</span><h2 id="sos-title">Need immediate help?</h2></div><ShieldAlert size={20}/></div>
      {!confirmed ? <><button className={`${styles.sosButton} ${armed?styles.armed:""}`} type="button" onPointerDown={startHold} onPointerUp={cancelHold} onPointerLeave={cancelHold} onPointerCancel={cancelHold} onKeyDown={(e)=>{if(e.key==="Enter"||e.key===" ")startHold()}} onKeyUp={cancelHold} aria-label="Press and hold to prepare an SOS request"><span className={styles.sosRing}><Siren size={44}/></span><b>{armed?"KEEP HOLDING…":"PRESS AND HOLD"}</b><span>TO PREPARE SOS</span></button><p className={styles.hint}><CircleHelp size={14}/> Hold for one second to continue. This web page cannot transmit a live SOS.</p></> : <div className={styles.confirmBanner}><CheckCircle2 size={19}/><div><b>Request details ready</b><span>Nothing has been sent. Complete the details below to review.</span></div><button type="button" onClick={()=>{setConfirmed(false);setNotice("")}}>Cancel</button></div>}
    </section>
    <section className={styles.statusPanel}><div className={styles.panelTitle}><div><span className={styles.eyebrow}>COMMUNICATION STATUS</span><h2>What this device can reach</h2></div><span className={styles.unavailable}>UNAVAILABLE</span></div><div className={styles.statusRows}><div><span className={styles.statusIcon}><Radio size={16}/></span><span><b>Device connectivity</b><small>Browser status only · not reported</small></span><i>Unknown</i></div><div><span className={styles.statusIcon}><span className={styles.meshGlyph}>◉</span></span><span><b>Mesh network</b><small>Mesh requires the mobile app</small></span><i>Unavailable</i></div><div><span className={styles.statusIcon}><MapPin size={16}/></span><span><b>Gateway connectivity</b><small>No gateway status in this interface</small></span><i>Unknown</i></div><div><span className={styles.statusIcon}><CheckCircle2 size={16}/></span><span><b>SOS delivery</b><small>No request submitted</small></span><i>Not sent</i></div></div></section>
    {confirmed&&<form className={styles.formPanel} onSubmit={submit}><div className={styles.panelTitle}><div><span className={styles.eyebrow}>REQUEST DETAILS</span><h2>Tell responders what’s happening</h2></div></div><label>Emergency category<select value={category} onChange={(e)=>setCategory(e.target.value)}>{categories.map((item)=><option key={item}>{item}</option>)}</select></label><label>Short description<textarea value={message} onChange={(e)=>setMessage(e.target.value)} rows={3} maxLength={280} placeholder="What happened? What help is needed?"/></label><div className={styles.formGrid}><label>People needing help<input type="number" min="1" max="10000" value={people} onChange={(e)=>setPeople(e.target.value)}/></label><label>Location (optional)<input value={location} onChange={(e)=>setLocation(e.target.value)} placeholder="Describe a nearby landmark"/></label></div><div className={styles.voiceNote}><span>VOICE TRIAGE</span><p>On-device voice triage is available in the Android mobile app, not this web interface.</p></div><button className={styles.submitButton} type="submit">Review emergency request <ShieldAlert size={16}/></button>{notice&&<div className={styles.warning} role="alert"><ShieldAlert size={18}/><p>{notice}</p></div>}<p className={styles.notSent}>No emergency request is transmitted or stored by this page. No reference ID or delivery acknowledgement is available.</p></form>}
    <aside className={styles.safety}><ShieldAlert size={17}/><p><b>If you are in immediate danger, contact local emergency services whenever possible.</b><br/>MeshSOS is a project prototype and is not a replacement for official emergency response.</p></aside>
    <footer className={styles.footer}><span>MeshSOS · Emergency interface</span><Link href="/dashboard">Rescue dashboard <ArrowLeft size={12}/></Link></footer>
  </div></main>
}
