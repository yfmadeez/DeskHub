'use strict';

// The Remote Mic app on the computer you control. remote-mic.ps1 shows this page in its window.

const READY_GAP_MS = 30000;    // announce this computer at most this often
const LINK_REUSE_MS = 300000;  // copying again within this time gives the same link
const CABLE = /vb-audio|cable in/i;

const params = new URLSearchParams(location.search);
const page = params.get('page') || 'https://yfmadeez.github.io/DeskHub/mic/';
server = (params.get('server') || DEFAULT_SERVER).replace(/\/+$/, '');
stun = params.get('stun') || DEFAULT_STUN;

const player = $('player');
let session = '';              // the call being answered
let lastReady = 0;
let readyTimer = null;
let waiting = null;            // { s, conn, link, made }: the connection that the last copied link offers
const seen = new Set();        // calls already answered

function statusChanged(state, text) {
  if (window.chrome && chrome.webview) chrome.webview.postMessage(JSON.stringify({ state, text }));
}

// While a copied link waits for its reply code, remote-mic.ps1 looks for the code in the clipboard.
function watchClipboard(on) {
  if (window.chrome && chrome.webview) chrome.webview.postMessage(JSON.stringify({ waiting: on }));
}

function onConnected() {
  $('replyNote').textContent = '';
  if (player.sinkId) setStatus('live', 'Connected. Apps here can hear your mic.');
  else setStatus('error', 'Connected, but there is no virtual cable to play into.');
}

// ---------- the link ----------

function link() {
  const p = new URLSearchParams({ c: prettyCode(code) });
  if (server !== DEFAULT_SERVER) p.set('s', server);
  if (stun !== DEFAULT_STUN) p.set('u', stun);
  return `${page}#${p}`;
}

// The copied link also carries this side of a connection, for networks without the pairing server.
// The QR code does not, because it would become too dense to scan.
// Copying again gives the same link for a while, so the one already opened elsewhere keeps working.
async function linkWithOffer() {
  if (waiting && waiting.link && Date.now() - waiting.made < LINK_REUSE_MS) return waiting.link;
  dropWaiting();
  const s = crypto.randomUUID().slice(0, 8);
  const conn = makeConnection(() => {
    byHand = false;
    endCall();
    waitForCall();
    $('replyNote').textContent = 'The connection was lost, or one of the networks blocks direct connections. Click "Copy mic link" to try again.';
  });
  const mine = waiting = { s, conn, link: '', made: Date.now() };
  conn.addEventListener('track', (ev) => { if (conn === pc) play(new MediaStream([ev.track])); });
  conn.addTransceiver('audio', { direction: 'recvonly' });
  // Closes at once when the other side stops, which the pairing server would otherwise tell us.
  conn.createDataChannel('end').addEventListener('close', () => { if (conn === pc) { byHand = false; endCall(); waitForCall(); } });
  await conn.setLocalDescription(await conn.createOffer());
  await gathered(conn);
  mine.link = `${link()}&o=${await packText(JSON.stringify({ s, sdp: conn.localDescription.sdp }))}`;
  if (mine !== waiting) throw new Error('A new link was made meanwhile.');
  watchClipboard(true);
  return mine.link;
}

function dropWaiting() {
  if (waiting) waiting.conn.close();
  waiting = null;
  watchClipboard(false);
}

// Text from the clipboard may be anything, so ignore it unless it is the reply to the current link.
async function useCopiedReply(text) {
  const msg = await unseal(text, channel.key).catch(() => null);
  if (!msg || msg.kind !== 'reply' || !waiting || msg.s !== waiting.s) return;
  log('reply code: found in the clipboard');
  await useReply(text);
}

async function useReply(text) {
  let msg;
  try {
    msg = await unseal(text.replace(/\s+/g, ''), channel.key);
  } catch (e) {
    log('reply code: not readable with this link');
    $('replyNote').textContent = 'That is not a complete reply code for this link. Copy it again on the mic page.';
    return;
  }
  if (!waiting || msg.s !== waiting.s) {
    log('reply code: for an older link');
    $('replyNote').textContent = 'That reply code belongs to an older link. Click "Copy mic link" and open the new link where you are sitting.';
    return;
  }
  log(`reply code: accepted, the other side's addresses: ${addressKinds(msg.sdp)}`);
  const { conn } = waiting;
  waiting = null;
  watchClipboard(false);
  clearTimeout(readyTimer);
  endCall();
  pc = conn;
  byHand = true;
  $('replyNote').textContent = '';
  setStatus('busy', 'Connecting to your mic…');
  await conn.setRemoteDescription({ type: 'answer', sdp: msg.sdp }).catch((e) => setStatus('error', 'Could not use the reply code: ' + e.message));
}

function drawLink() {
  const qr = qrcode(0, 'M');
  qr.addData(link());
  qr.make();
  const n = qr.getModuleCount();
  const canvas = $('qr');
  canvas.width = canvas.height = n + 8;  // a blank edge of 4 on each side
  const g = canvas.getContext('2d');
  g.fillStyle = '#fff';
  g.fillRect(0, 0, n + 8, n + 8);
  g.fillStyle = '#000';
  for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) if (qr.isDark(y, x)) g.fillRect(x + 4, y + 4, 1, 1);
}

// The saved link is used only while "Keep the same link" is on.
async function useLink(c) {
  dropWaiting();
  code = c;
  save('code', load('keep', false) ? code : '');
  lastReady = 0;
  drawLink();
  await openChannel();
}

async function makeNewLink() {
  await hangUp();
  await useLink(newCode());
}

async function hangUp() {
  dropWaiting();
  clearTimeout(readyTimer);
  if (pc && !byHand) await send({ kind: 'bye' }).catch(() => {});
  byHand = false;
  endCall();
}

function endCall() {
  session = '';
  closeConnection();
  player.srcObject = null;
  stopMeter();
}

// ---------- answering ----------

// The copied link works without the pairing server, so this is not an error here.
function onChannelProblem() {
  setStatus('off', 'Ready. The pairing server does not answer here, so use "Copy mic link" and the reply code, not the QR code.');
}

function onChannelOpen() {
  if (!connected() && !byHand) waitForCall();
}

function onMessage(msg) {
  if (byHand) return;
  if (msg.kind === 'offer' && !seen.has(msg.s)) {
    seen.add(msg.s);
    answer(msg);
  } else if (msg.kind === 'bye' && msg.s === session) {
    endCall();
    setStatus('off', 'Ready. Open the mic link where you are sitting.');
  }
}

// Say that this computer is waiting, so an open page calls right away.
function waitForCall() {
  setStatus('off', 'Ready. Open the mic link where you are sitting.');
  clearTimeout(readyTimer);
  readyTimer = setTimeout(() => {
    if (connected()) return;
    lastReady = Date.now();
    send({ kind: 'ready' }).catch(() => {});  // the page also keeps trying by itself
  }, Math.max(0, lastReady + READY_GAP_MS - Date.now()));
}

async function answer(msg) {
  clearTimeout(readyTimer);
  session = msg.s;
  setStatus('busy', 'Connecting to your mic…');
  const conn = newConnection(() => { endCall(); waitForCall(); });
  conn.addEventListener('track', (ev) => { if (conn === pc) play(new MediaStream([ev.track])); });
  try {
    await conn.setRemoteDescription({ type: 'offer', sdp: msg.sdp });
    await conn.setLocalDescription(await conn.createAnswer());
    await gathered(conn);
    if (conn === pc) await send({ kind: 'answer', s: msg.s, sdp: conn.localDescription.sdp });
  } catch (e) {
    if (conn === pc) setStatus('error', 'Could not answer: ' + e.message);
  }
}

async function play(stream) {
  player.muted = !player.sinkId;
  player.srcObject = stream;
  startMeter(stream);
  try {
    await player.play();
  } catch (e) {
    if (player.srcObject === stream) setStatus('error', 'The sound could not start: ' + e.message);
  }
}

// ---------- where the sound goes ----------

async function refreshOutputs() {
  const outs = (await navigator.mediaDevices.enumerateDevices()).filter((d) => d.kind === 'audiooutput');
  const real = outs.filter((d) => d.deviceId !== 'default' && d.deviceId !== 'communications');
  const def = outs.find((d) => d.deviceId === 'default');
  const isDefault = (d) => !!def && def.label.endsWith(d.label);
  const cables = real.filter((d) => CABLE.test(d.label));
  // Prefer a cable input that is not the default speaker: echo cancellation in some apps removes
  // whatever the default speaker plays. The driver has two inputs, "CABLE Input" and "CABLE In 16ch".
  const best = cables.find((d) => !isDefault(d) && !/16\s*ch/i.test(d.label)) || cables.find((d) => !isDefault(d)) || cables[0];
  const chosen = real.find((d) => d.deviceId === load('outId', '')) || best;
  log(`outputs: ${real.length}, virtual cable ${chosen && CABLE.test(chosen.label) ? 'chosen' : cables.length ? 'found but not chosen' : 'not found'}`);
  $('outSelect').replaceChildren(...real.map((d) => new Option(d.label || 'Unnamed device', d.deviceId, false, d === chosen)));
  if (!chosen) $('outSelect').prepend(new Option('No virtual cable found', '', false, true));
  await setOutput(chosen ? chosen.deviceId : '');
  if (!chosen) warn('VB-CABLE was not found. Run install-mic.bat to install it. If you just did, restart this computer.');
  else if (def && CABLE.test(def.label)) warn('The virtual cable is this computer\'s default speaker, so people on your calls would hear this computer\'s sounds. In Windows sound settings, choose your normal speakers as the output.');
  else warn('');
}

// With no cable the sound stays muted, so your voice never comes out of the speakers here.
async function setOutput(id) {
  try {
    if (player.sinkId !== id) await player.setSinkId(id);
    player.muted = !id;
    if (connected()) onConnected();
  } catch (e) {
    player.muted = true;
    setStatus('error', 'Could not use that output device: ' + e.message);
  }
}

// ---------- window ----------

// Preparing the link can take a few seconds, and the browser only allows copying while this window is
// in front. So if that fails, the link is ready and the next click copies it at once.
$('copyLink').onclick = async () => {
  const button = $('copyLink');
  button.disabled = true;
  button.textContent = 'Preparing the link…';
  let label = 'Copied';
  try {
    await navigator.clipboard.writeText(await linkWithOffer());
    log('link: copied');
  } catch (e) {
    log(`link: not copied: ${e.message}`);
    label = 'Not copied. Click again.';
  }
  button.disabled = false;
  button.textContent = label;
  setTimeout(() => { if (!button.disabled) button.textContent = 'Copy mic link'; }, label === 'Copied' ? 1500 : 6000);
};
$('replyIn').oninput = (ev) => {
  const text = ev.target.value;
  ev.target.value = '';
  useReply(text);
};
$('newLink').onclick = makeNewLink;
$('keep').checked = load('keep', false);
$('keep').onchange = (ev) => { save('keep', ev.target.checked); save('code', ev.target.checked ? code : ''); };
$('outSelect').onchange = (ev) => { save('outId', ev.target.value); refreshOutputs(); };

async function start() {
  // Names of sound devices are only available after a mic was opened once.
  try {
    const s = await navigator.mediaDevices.getUserMedia({ audio: true });
    s.getTracks().forEach((t) => t.stop());
  } catch (e) { /* the warning about the missing cable covers this */ }
  await refreshOutputs();
  navigator.mediaDevices.addEventListener('devicechange', refreshOutputs);
  if (window.chrome && chrome.webview) {
    chrome.webview.addEventListener('message', async (ev) => {
      if (ev.data.startsWith('reply:')) await useCopiedReply(ev.data.slice(6));
      if (ev.data !== 'locked') return;
      if (load('keep', false)) { await hangUp(); waitForCall(); } else await makeNewLink();
    });
  }
  await useLink((load('keep', false) && load('code', '')) || newCode());
}

start().catch((e) => setStatus('error', 'Could not start: ' + e.message));
