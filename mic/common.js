'use strict';

// Remote Mic, the part both sides share. The page on the computer (or phone) you sit at sends its
// microphone; the Remote Mic app on the computer you control receives it and plays it into a virtual
// cable, which apps there use as their microphone.
//
// The sound goes directly between the two over encrypted WebRTC. To find each other they swap a few
// short messages through a public ntfy server. Those messages are encrypted with a key made from the
// code in the link, so the server can neither read nor fake them.
//
// Some networks cannot use that server. So the copied link also carries the receiver's side of the
// connection, and the page can give its side back as a reply code to paste into the Remote Mic app.

const ROLE = document.body.dataset.role;         // send or receive
const MAX_CLOCK_DIFFERENCE_MS = 300000;          // older messages are ignored
const MAX_MESSAGE = 4096;                        // ntfy's limit
const SERVER_WAIT_MS = 10000;                    // after this long without an answer, say so
const DEFAULT_SERVER = 'https://ntfy.sh';
const DEFAULT_STUN = 'stun:stun.l.google.com:19302';

const $ = (id) => document.getElementById(id);

const load = (key, def) => {
  const v = localStorage.getItem(key);
  return v === null ? def : JSON.parse(v);
};
const save = (key, value) => localStorage.setItem(key, JSON.stringify(value));

let server = DEFAULT_SERVER;
let stun = DEFAULT_STUN;
let code = '';                 // the secret in the link
let channel = null;            // { topic, key, events } while there is a code
let pc = null;
let byHand = false;            // connecting with a reply code, so the pairing server does not matter
let meter = null;

// ---------- debug log ----------

// Kept only in memory, for "Copy debug log". It must never hold the link, its code or an address, so
// log only fixed words and error messages, from which anything that looks like one is removed.
const logLines = [];

function log(text) {
  const clean = String(text)
    .replace(/[\w+/=-]{20,}/g, '[removed]')
    .replace(/\b\d{1,3}(\.\d{1,3}){3}\b/g, '[address]')
    .replace(/[0-9a-f]*(:[0-9a-f]*){3,}/gi, '[address]');
  logLines.push(`${new Date().toTimeString().slice(0, 8)} ${clean}`);
  if (logLines.length > 300) logLines.shift();
}

window.addEventListener('error', (ev) => log(`page error: ${ev.message}`));
window.addEventListener('unhandledrejection', (ev) => log(`page error: ${ev.reason && ev.reason.message}`));

// Which kinds of address were found, for example "host/udp 2, srflx/udp 1". Direct connections between
// two networks need a srflx one on each side.
function addressKinds(sdp) {
  const kinds = {};
  for (const [, protocol, kind] of sdp.matchAll(/^a=candidate:\S+ \d+ (\S+) .* typ (\S+)/gm)) {
    const k = `${kind}/${protocol.toLowerCase()}`;
    kinds[k] = (kinds[k] || 0) + 1;
  }
  return Object.entries(kinds).map(([k, n]) => `${k} ${n}`).join(', ') || 'none';
}

$('copyLog').onclick = async () => {
  const button = $('copyLog');
  const text = [`Remote Mic debug log, ${ROLE} side, ${new Date().toDateString()}`, navigator.userAgent, ...logLines].join('\n');
  const ok = await navigator.clipboard.writeText(text).then(() => true, () => false);
  button.textContent = ok ? 'Copied' : 'Could not copy. Click again.';
  setTimeout(() => { button.textContent = 'Copy debug log'; }, 1500);
};

// state: off, busy, live, muted or error. Each side adds what else has to follow it.
function setStatus(state, text) {
  if ($('status').textContent !== text) log(`status: ${text}`);
  $('status').className = state;
  $('status').textContent = text;
  statusChanged(state, text);
}

function connected() {
  return !!pc && pc.connectionState === 'connected';
}

function warn(text) {
  $('warning').textContent = text;
  $('warning').hidden = !text;
}

// ---------- the code in the link ----------

const ALPHABET = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';  // no I, L, O or U, which are easy to misread
const CODE_LENGTH = 26;                               // 130 random bits

function newCode() {
  const bytes = crypto.getRandomValues(new Uint8Array(CODE_LENGTH));
  return Array.from(bytes, (b) => ALPHABET[b % 32]).join('');
}

function cleanCode(text) {
  const c = text.toUpperCase().replace(/[^0-9A-Z]/g, '').replace(/O/g, '0').replace(/[IL]/g, '1');
  return c.length === CODE_LENGTH && !c.includes('U') ? c : '';
}

const prettyCode = (c) => c.replace(/(.{5})(?=.{5})/g, '$1-');

const bytesOf = (text) => new TextEncoder().encode(text);

async function openChannel() {
  if (channel) channel.events.close();
  channel = null;
  if (!code) return;
  const forCode = code;
  const base = await crypto.subtle.importKey('raw', bytesOf(code), 'HKDF', false, ['deriveBits', 'deriveKey']);
  const derive = (info) => ({ name: 'HKDF', hash: 'SHA-256', salt: bytesOf('deskhub remote mic'), info: bytesOf(info) });
  const id = new Uint8Array(await crypto.subtle.deriveBits(derive('topic'), base, 128));
  const key = await crypto.subtle.deriveKey(derive('key'), base, { name: 'AES-GCM', length: 256 }, false, ['encrypt', 'decrypt']);
  if (forCode !== code) return;  // the code was changed meanwhile
  const topic = 'deskhub-' + Array.from(id, (b) => b.toString(16).padStart(2, '0')).join('');
  const events = new EventSource(`${server}/${topic}/sse`);
  channel = { topic, key, events };
  // Some networks neither let the server answer nor report an error.
  const silent = setTimeout(() => {
    if (!channel || channel.events !== events) return;
    log('pairing server: no answer yet');
    if (!connected() && !byHand) onChannelProblem();
  }, SERVER_WAIT_MS);
  // Both the browser and ntfy fire an "open" event. Only ntfy's means that messages will now arrive.
  events.addEventListener('open', (ev) => {
    if (!(ev instanceof MessageEvent)) { log('pairing server: connected'); return; }
    clearTimeout(silent);
    log('pairing server: listening');
    onChannelOpen();
  });
  events.addEventListener('error', () => {
    clearTimeout(silent);
    log(`pairing server: connection error${events.readyState === EventSource.CLOSED ? ', gave up for a minute' : ''}`);
    if (channel && channel.events === events && !connected() && !byHand) onChannelProblem();
    // The browser gives up for good after some errors, for example "too many requests".
    if (events.readyState === EventSource.CLOSED) {
      setTimeout(() => { if (channel && channel.events === events) openChannel(); }, 60000);
    }
  });
  events.onmessage = async (ev) => {
    let msg;
    try {
      msg = await unseal(JSON.parse(ev.data).message, key);
    } catch (e) {
      return;  // not from our other computer
    }
    if (!channel || channel.events !== events || msg.from === ROLE) return;
    if (Math.abs(Date.now() - msg.t) > MAX_CLOCK_DIFFERENCE_MS) {
      if (!connected()) setStatus('error', 'The clocks of the two computers differ by more than 5 minutes. Correct the time and try again.');
      return;
    }
    log(`received: ${msg.kind}`);
    onMessage(msg);
  };
}

async function pipe(bytes, transform) {
  return new Uint8Array(await new Response(new Blob([bytes]).stream().pipeThrough(transform)).arrayBuffer());
}

// Compressed text for the link: base64 with the characters that are safe in an address.
async function packText(text) {
  const bytes = await pipe(bytesOf(text), new CompressionStream('deflate-raw'));
  return btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

async function unpackText(packed) {
  const bytes = Uint8Array.from(atob(packed.replace(/-/g, '+').replace(/_/g, '/')), (c) => c.charCodeAt(0));
  return new TextDecoder().decode(await pipe(bytes, new DecompressionStream('deflate-raw')));
}

async function seal(msg, key) {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const packed = await pipe(bytesOf(JSON.stringify(msg)), new CompressionStream('deflate-raw'));
  const box = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, key, packed));
  return btoa(String.fromCharCode(...iv, ...box));
}

async function unseal(text, key) {
  const all = Uint8Array.from(atob(text), (c) => c.charCodeAt(0));
  const packed = await crypto.subtle.decrypt({ name: 'AES-GCM', iv: all.slice(0, 12) }, key, all.slice(12));
  return JSON.parse(new TextDecoder().decode(await pipe(packed, new DecompressionStream('deflate-raw'))));
}

async function send(msg) {
  if (!channel) throw new Error('There is no link yet.');
  const body = await seal(Object.assign({ from: ROLE, t: Date.now() }, msg), channel.key);
  if (body.length > MAX_MESSAGE) throw new Error('The connection details are too long to send.');
  // cache=no, firebase=no: the server passes the message on and does not keep it.
  const r = await fetch(`${server}/${channel.topic}?cache=no&firebase=no`, { method: 'POST', body, signal: AbortSignal.timeout(8000) })
    .catch((e) => {
      log(`sending ${msg.kind}: ${e.name} ${e.message}`);
      throw new Error(`The pairing server (${new URL(server).host}) does not work on this network.`);
    });
  log(`sending ${msg.kind}: answer ${r.status}`);
  if (r.status === 429) throw new Error('The pairing server is limiting messages.');
  if (!r.ok) throw new Error(`The pairing server answered with error ${r.status}.`);
}

// ---------- the connection ----------

function closeConnection() {
  if (pc) pc.close();
  pc = null;
}

function newConnection(onLost) {
  closeConnection();
  pc = makeConnection(onLost);
  return pc;
}

// Its events count only while it is the current connection.
function makeConnection(onLost) {
  const conn = new RTCPeerConnection({ iceServers: [{ urls: stun }] });
  conn.addEventListener('iceconnectionstatechange', () => log(`path: ${conn.iceConnectionState}`));
  conn.addEventListener('connectionstatechange', () => {
    log(`connection: ${conn.connectionState}`);
    if (conn !== pc) return;
    const s = conn.connectionState;
    if (s === 'connected') {
      onConnected();
    } else if (s === 'failed') {
      onLost();
    } else if (s === 'disconnected') {
      setStatus('busy', 'Connection interrupted…');
      // Connecting by hand again takes effort, so then wait until the browser gives up by itself.
      if (!byHand) setTimeout(() => { if (conn === pc && !connected()) onLost(); }, 8000);
    }
  });
  return conn;
}

// Wait until the network addresses are in the description, so one message is enough.
function gathered(conn) {
  return new Promise((done) => {
    const began = Date.now();
    let over = false;
    const resolve = () => {
      if (over) return;
      over = true;
      log(`own addresses after ${Date.now() - began} ms (${conn.iceGatheringState}): ${addressKinds(conn.localDescription ? conn.localDescription.sdp : '')}`);
      done();
    };
    if (conn.iceGatheringState === 'complete') { resolve(); return; }
    const timer = setTimeout(resolve, 4000);
    conn.addEventListener('icegatheringstatechange', () => {
      if (conn.iceGatheringState !== 'complete') return;
      clearTimeout(timer);
      resolve();
    });
  });
}

// ---------- level meter ----------

function startMeter(stream) {
  stopMeter();
  const ctx = new AudioContext();
  const analyser = ctx.createAnalyser();
  analyser.fftSize = 1024;
  ctx.createMediaStreamSource(stream).connect(analyser);
  const buf = new Uint8Array(analyser.fftSize);
  const timer = setInterval(() => {
    analyser.getByteTimeDomainData(buf);
    const peak = buf.reduce((max, v) => Math.max(max, Math.abs(v - 128)), 0);
    $('level').style.width = Math.min(100, Math.round((peak / 128) * 160)) + '%';
  }, 100);
  meter = { ctx, timer };
}

function stopMeter() {
  if (!meter) return;
  clearInterval(meter.timer);
  meter.ctx.close();
  meter = null;
  $('level').style.width = '0';
}
