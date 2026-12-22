'use strict';

// The page on the computer you sit at. It receives PDFs from the print window on the remote computer
// and hands them to this browser's own print window, which knows the printers here. The link carries
// the code after the "#", which browsers never send to the website. Documents stay in this page's
// memory and are gone when it closes.

const ANSWER_WAIT_MS = 20000;            // how long to wait for an answer
const RETRY_FIRST_MS = 5000;             // pause before trying again; doubles each time...
const RETRY_MAX_MS = 600000;             // ...up to this, to stay under the server's daily limit

let session = '';              // id of the latest call
let attempts = 0;
let retryTimer = null;
let pipeline = null;           // the open data channel
let incoming = null;           // the document that is arriving
let remoteName = '';
let toPrint = null;            // printed as soon as this page is on the screen

function statusChanged() {}
function onConnected() {}      // the data channel opens a moment later; that is what counts here

// ---------- calling the remote computer ----------

async function call() {
  clearTimeout(retryTimer);
  const mine = session = crypto.randomUUID();
  setStatus('busy', 'Connecting to the remote computer…');
  const conn = newConnection(() => { attempts = 0; retry('Connection lost.'); });
  const dc = conn.createDataChannel('print');
  dc.binaryType = 'arraybuffer';
  dc.onopen = () => {
    if (conn !== pc) return;
    attempts = 0;
    clearTimeout(retryTimer);
    pipeline = dc;
    tell({ kind: 'hello', name: load('name', ''), label: describeBrowser() });
  };
  dc.onmessage = (ev) => receive(ev.data);
  dc.onclose = () => { if (pipeline === dc) { pipeline = null; incoming = null; if (conn === pc) retry('Connection lost.'); } };
  try {
    await conn.setLocalDescription(await conn.createOffer());
    await gathered(conn);
    if (session !== mine) return;
    await send({ kind: 'offer', s: mine, sdp: conn.localDescription.sdp });
  } catch (e) {
    if (session === mine) retry(e.message);
    return;
  }
  if (session !== mine || pipeline) return;
  retryTimer = setTimeout(() => {
    if (session !== mine || pipeline) return;
    retry(conn.signalingState === 'stable'
      ? 'The remote computer answered, but this network blocks the direct connection.'
      : 'The remote computer did not answer. Is its print window open, and is this its newest link?');
  }, ANSWER_WAIT_MS);
}

function retry(reason) {
  clearTimeout(retryTimer);
  const pause = Math.min(RETRY_FIRST_MS * 2 ** attempts, RETRY_MAX_MS);
  attempts += 1;
  setStatus('error', `${reason} Trying again…`);
  retryTimer = setTimeout(call, pause);
}

function onChannelOpen() {
  if (!pipeline) call();
}

function onMessage(msg) {
  if (msg.kind === 'ready') {
    if (pipeline) return;
    attempts = 0;
    call();
  } else if (msg.kind === 'answer' && msg.s === session && pc && pc.signalingState === 'have-local-offer') {
    pc.setRemoteDescription({ type: 'answer', sdp: msg.sdp }).catch((e) => retry(e.message));
  }
}

function tell(msg) {
  if (pipeline && pipeline.readyState === 'open') pipeline.send(JSON.stringify(msg));
}

function describeBrowser() {
  const ua = navigator.userAgent;
  const browser = /Edg\//.test(ua) ? 'Edge' : /Firefox\//.test(ua) ? 'Firefox' : /Chrome\//.test(ua) ? 'Chrome' : /Safari\//.test(ua) ? 'Safari' : 'Browser';
  const system = /Windows/.test(ua) ? 'Windows' : /CrOS/.test(ua) ? 'ChromeOS' : /iPhone|iPad/.test(ua) ? 'iOS' : /Android/.test(ua) ? 'Android' : /Mac OS/.test(ua) ? 'Mac' : /Linux/.test(ua) ? 'Linux' : 'this device';
  return `${browser} on ${system}`;
}

// ---------- receiving ----------

function receive(data) {
  if (typeof data !== 'string') {
    if (!incoming) return;
    incoming.parts.push(data);
    incoming.got += data.byteLength;
    setStatus('busy', `Receiving "${incoming.name}"… ${Math.floor((incoming.got / incoming.size) * 100)}%`);
    if (incoming.got >= incoming.size) finish();
    return;
  }
  const msg = JSON.parse(data);
  if (msg.kind === 'hello') {
    remoteName = msg.name;
    showConnected();
  } else if (msg.kind === 'name') {
    save('name', msg.name);
    $('nameIn').value = msg.name;
  } else if (msg.kind === 'doc') {
    incoming = { id: msg.id, name: msg.name, size: msg.size, parts: [], got: 0 };
  } else if (msg.kind === 'bye') {
    remoteName = '';
    clearTimeout(retryTimer);
    session = '';
    pipeline = null;
    closeConnection();
    if (channel) channel.events.close();
    setStatus('error', 'The remote computer ended the connection. Open its new link to connect again.');
  }
}

function showConnected() {
  setStatus('live', `Connected to ${remoteName}.`);
}

function finish() {
  const doc = incoming;
  incoming = null;
  doc.url = URL.createObjectURL(new Blob(doc.parts, { type: 'application/pdf' }));
  doc.parts = null;
  showConnected();
  tell({ kind: 'got', id: doc.id });
  addToList(doc);
  if (document.hidden) {
    toPrint = doc;
    document.title = '● Document to print';
  } else {
    print(doc);
  }
}

function addToList(doc) {
  const li = document.createElement('li');
  const title = document.createElement('span');
  title.className = 'title';
  title.textContent = doc.name;
  const printButton = document.createElement('button');
  printButton.className = 'primary';
  printButton.textContent = 'Print';
  printButton.onclick = () => print(doc);
  const openButton = document.createElement('button');
  openButton.textContent = 'Open';
  openButton.onclick = () => window.open(doc.url);
  const removeButton = document.createElement('button');
  removeButton.textContent = 'Remove';
  removeButton.onclick = () => { URL.revokeObjectURL(doc.url); li.remove(); };
  li.append(title, printButton, openButton, removeButton);
  $('docs').prepend(li);
}

function print(doc) {
  toPrint = null;
  document.title = 'DeskHub Print';
  const old = $('printFrame');
  if (old) old.remove();
  const frame = document.createElement('iframe');
  frame.id = 'printFrame';
  frame.onload = () => {
    // The PDF viewer inside the frame needs a moment before it can print.
    setTimeout(() => {
      try {
        frame.contentWindow.focus();
        frame.contentWindow.print();
        tell({ kind: 'opened', id: doc.id });
      } catch (e) {
        window.open(doc.url);    // some browsers only print a PDF from its own tab
      }
    }, 300);
  };
  frame.src = doc.url;
  document.body.append(frame);
}

document.addEventListener('visibilitychange', () => { if (!document.hidden && toPrint) print(toPrint); });
window.addEventListener('pagehide', () => tell({ kind: 'bye' }));

// ---------- page ----------

// Accepts a whole link or just the code.
function readLink(text) {
  const p = new URLSearchParams(text.includes('#') ? text.slice(text.indexOf('#') + 1) : 'c=' + text.trim());
  code = cleanCode(p.get('c') || '');
  server = p.get('s') || DEFAULT_SERVER;
  stun = p.get('u') || DEFAULT_STUN;
  return !!code;
}

function openLink() {
  $('codePanel').hidden = true;
  $('mainPanel').hidden = false;
  openChannel().catch((e) => setStatus('error', 'Could not start: ' + e.message));
}

$('nameIn').value = load('name', '');
$('nameIn').onchange = (ev) => {
  const name = ev.target.value.trim();
  save('name', name);
  tell({ kind: 'name', name });
};
$('useCode').onclick = () => {
  if (readLink($('codeIn').value)) openLink();
  else $('codeNote').textContent = 'That is not a complete link or code. Copy it again on the remote computer.';
};
window.addEventListener('online', () => { if (code && !pipeline) { attempts = 0; call(); } });
window.addEventListener('hashchange', () => location.reload());

if (readLink(location.hash)) openLink();
else $('codePanel').hidden = false;
