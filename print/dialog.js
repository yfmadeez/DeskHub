'use strict';

// The print window on the computer you control. print.ps1 shows this page and does the Windows part:
// documents, printers and printing. This page has the choices, the preview and the direct connection
// to the page (index.html) that is open on the computer you sit at.

const READY_GAP_MS = 30000;              // announce this computer at most this often
const CHUNK = 65536;                     // documents are sent in pieces of this size
const MAX_BUFFERED = 4 * 1024 * 1024;    // wait when this much is still on its way
const IN_BROWSER = '\u0000browser';      // "printer": the print window of the browser where you sit

const params = new URLSearchParams(location.search);
const page = params.get('page') || 'https://yfmadeez.github.io/DeskHub/print/';
server = (params.get('server') || DEFAULT_SERVER).replace(/\/+$/, '');
stun = params.get('stun') || DEFAULT_STUN;

const host = window.chrome.webview;
const tellWindows = (msg) => host.postMessage(JSON.stringify(msg));

let doc = null;                // { id, name, pages: [{ w, h }] }
let place = load('place', 'remote');
let printers = [];
let abilities = null;          // what the chosen printer can do
let devmode = '';              // the printer's own settings, if they were opened
let previews = {};             // page number -> picture file
let asked = new Set();         // previews already asked for
let shown = 0;                 // the sheet in the preview
let busy = false;
let remote = '';               // the name of this computer
let found = { key: '', name: '', source: '' };     // what Windows knows about the computer you sit at
let caller = null;             // { name, label } of the connected page
let pipeline = null;           // its data channel

// ---------- names and places ----------

function localName() {
  return (caller && caller.name) || found.name || '';
}
const localText = () => localName() || 'the local computer';

function drawPlaces() {
  const name = localName();
  $('localName').textContent = name || 'Name not known yet';
  $('localNote').textContent = caller ? `Connected, ${caller.label}`
    : found.source === 'AnyDesk' || found.source === 'Remote Desktop' ? `Name from ${found.source}` : '';
  $('remoteName').textContent = remote;
  $('remoteNote').textContent = 'This computer';
  $('rename').textContent = name ? 'Change the local computer\'s name' : 'Name the local computer';
  for (const b of document.querySelectorAll('.place')) {
    b.setAttribute('aria-checked', String(b.dataset.place === place));
    b.tabIndex = b.dataset.place === place ? 0 : -1;
  }
  for (const el of document.querySelectorAll('.localNameText')) el.textContent = localText();
}

function choosePlace(p) {
  place = p;
  save('place', p);
  drawPlaces();
  drawPrinters();
}

function drawPrinters() {
  const mine = printers.filter((p) => (place === 'local' ? p.via : !p.via));
  const options = mine.map((p) => new Option(p.name + (p.offline ? ' (offline)' : p.via && !p.name.startsWith(p.via) ? ` (through ${p.via})` : ''), p.name));
  if (place === 'local') options.unshift(new Option('Pick there, in the browser\'s print window', IN_BROWSER));
  if (!options.length) options.push(new Option('No printer is installed on this computer', ''));
  $('printer').replaceChildren(...options);
  const names = options.map((o) => o.value);
  const saved = load('printer-' + place, '');
  const usual = place === 'local' ? (pipeline || !mine.length ? IN_BROWSER : mine[0].name) : (mine.find((p) => p.default) || mine[0] || { name: '' }).name;
  $('printer').value = names.includes(saved) && !(place === 'local' && pipeline) ? saved : usual;
  printerChanged();
}

const viaBrowser = () => $('printer').value === IN_BROWSER;

function printerChanged() {
  const name = $('printer').value;
  $('connectBox').hidden = !viaBrowser();
  const through = printers.find((p) => p.name === name && p.via);
  $('viaNote').hidden = !through;
  if (through) $('viaNote').textContent = `${through.via} passes the document to a printer at ${localText()}.` + (through.via === 'AnyDesk' ? ' It may ask there which printer to use.' : '');
  $('connectSteps').hidden = !!pipeline;
  $('browserNote').hidden = !pipeline;
  $('options').hidden = viaBrowser() || !name;
  if (viaBrowser() || !name) {
    abilities = null;
    devmode = '';
  } else if (!abilities || abilities.printer !== name) {
    abilities = null;
    devmode = '';
    tellWindows({ cmd: 'abilities', printer: name, devmode: '' });
  }
  update();
}

// ---------- options ----------

const INCHES = navigator.language === 'en-US';       // sizes come in 1/100 inch
const sizeText = (p) => (INCHES ? `${+(p.w / 100).toFixed(1)} × ${+(p.h / 100).toFixed(1)} in`
  : `${Math.round(p.w * 0.254)} × ${Math.round(p.h * 0.254)} mm`);
const FALLBACK_PAPER = { w: 850, h: 1100 };

function fill(select, items, chosen) {
  select.replaceChildren(...items.map((i) => new Option(i.name, i.id, false, i.id === chosen)));
  select.disabled = !items.length;
  if (!items.length) select.append(new Option('Chosen by the printer', ''));
}

// The paper with the size of the document, if the printer has it.
function samePaper() {
  if (!doc || !abilities) return null;
  const p = doc.pages[0];
  const near = (a, b) => Math.abs(a - b) < 8;
  const fits = (q) => (near(q.w, p.w) && near(q.h, p.h)) || (near(q.w, p.h) && near(q.h, p.w));
  const now = abilities.papers.find((q) => q.id === abilities.now.paper);
  return now && fits(now) ? now : abilities.papers.find(fits) || null;
}

function showAbilities(a, fromPrinterWindow) {
  abilities = a;
  const same = fromPrinterWindow ? null : samePaper();
  fill($('paper'), a.papers, same ? same.id : a.now.paper);
  fill($('tray'), a.trays, a.now.tray);
  $('color').disabled = !a.color;
  $('color').value = !a.color ? 'grey' : fromPrinterWindow ? (a.now.color ? 'color' : 'grey') : load('color', a.now.color ? 'color' : 'grey');
  $('sides').disabled = !a.duplex;
  $('sides').value = !a.duplex ? 'one' : fromPrinterWindow ? a.now.sides : load('sides', a.now.sides);
  if (fromPrinterWindow) $('copies').value = a.now.copies;
  $('propertiesNote').hidden = !devmode;
  update();
}

function paper() {
  const p = abilities && abilities.papers.find((q) => String(q.id) === $('paper').value);
  return p || (doc && viaBrowser() ? doc.pages[0] : FALLBACK_PAPER);
}

function chosenPages() {
  const count = doc.pages.length;
  let pages;
  if (viaBrowser() || $('range').value === 'all') pages = doc.pages.map((_, i) => i + 1);
  else if ($('range').value === 'current') pages = [Math.min(currentPage, count)];
  else pages = parsePages($('custom').value, count);
  if (!pages || viaBrowser()) return pages;
  const parity = $('parity').value;
  return parity === 'all' ? pages : pages.filter((n) => (n % 2 === 1) === (parity === 'odd'));
}

let sheets = [];
let currentPage = 1;           // the page that "Only the page shown" means

function plan() {
  if (!doc) return [];
  const pages = chosenPages();
  if (!pages) return [];
  if (viaBrowser()) return pages.map((n) => ({ pages: [n], landscape: doc.pages[n - 1].w > doc.pages[n - 1].h, cols: 1, rows: 1, own: true }));
  return planSheets({ pages, perSheet: +$('perSheet').value, direction: $('direction').value, reverse: $('reverse').checked }, doc.pages, paper());
}

// ---------- preview ----------

function drawPreview() {
  $('emptyState').hidden = !!doc;
  $('sheet').hidden = !doc || !sheets.length;
  $('pager').hidden = !doc;
  if (!doc) return;
  shown = Math.max(0, Math.min(shown, sheets.length - 1));
  $('prev').disabled = shown === 0;
  $('next').disabled = shown >= sheets.length - 1;
  const s = sheets[shown];
  const word = viaBrowser() ? 'Page' : 'Sheet side';
  $('pageLabel').textContent = s ? `${word} ${shown + 1} of ${sheets.length}` : 'No pages chosen';
  if (!s) return;
  const p = s.own ? doc.pages[s.pages[0] - 1] : paper();
  const short = Math.min(p.w, p.h);
  const long = Math.max(p.w, p.h);
  const w = s.landscape ? long : short;
  const h = s.landscape ? short : long;
  const room = $('stage').getBoundingClientRect();
  const zoom = Math.min((room.width - 48) / w, (room.height - 48) / h);
  const box = $('sheet');
  box.className = $('color').value === 'grey' && !viaBrowser() ? 'grey' : '';
  box.style.width = w * zoom + 'px';
  box.style.height = h * zoom + 'px';
  box.style.gridTemplate = `repeat(${s.rows}, minmax(0, 1fr)) / repeat(${s.cols}, minmax(0, 1fr))`;
  const single = s.cols * s.rows === 1;
  // Printers can't reach the very edge, so fitted pages stay a little inside it, as on paper.
  const edge = single && s.own ? 1 : 0.96;
  box.replaceChildren(...s.pages.map((n) => {
    const size = doc.pages[n - 1];
    const cell = document.createElement('div');
    let k = fitIn(size, w, h, s.cols, s.rows) * edge;
    const same = Math.abs(size.w - w) < 10 && Math.abs(size.h - h) < 10;
    const scale = $('scale').value;
    if (single && !s.own) {
      if (scale === 'actual' || (scale === 'auto' && same)) k = 1;
      if (scale === 'custom') k = percent() / 100;
    }
    if (previews[n]) {
      const img = document.createElement('img');
      img.src = previews[n];
      img.alt = `Page ${n}`;
      img.style.width = size.w * k * zoom + 'px';
      img.style.height = size.h * k * zoom + 'px';
      cell.append(img);
    } else if (!asked.has(n)) {
      asked.add(n);
      tellWindows({ cmd: 'preview', id: doc.id, page: n });
    }
    return cell;
  }));
}

const percent = () => Math.max(10, Math.min(400, +$('percent').value || 100));
const copies = () => Math.max(1, Math.min(999, Math.round(+$('copies').value) || 1));

// Brings everything on the screen in line with the choices.
function update() {
  $('customBox').hidden = $('range').value !== 'custom';
  $('percentBox').hidden = $('scale').value !== 'custom';
  $('scale').disabled = $('perSheet').value !== '1';
  $('collateBox').hidden = copies() < 2;
  sheets = plan();
  const bad = !!doc && $('range').value === 'custom' && !viaBrowser() && !!$('custom').value && !parsePages($('custom').value, doc.pages.length);
  $('custom').classList.toggle('wrong', bad);
  drawPreview();
  $('go').textContent = `Print on ${place === 'local' ? localText() : remote}`;
  $('go').disabled = busy || !sheets.length || (viaBrowser() ? !pipeline : !abilities);
  $('cancel').disabled = busy;
  $('save').disabled = !doc || busy;
}

function info(waiting) {
  if (!doc) { $('docName').textContent = 'DeskHub Print'; $('docInfo').textContent = ''; return; }
  const p = doc.pages[0];
  $('docName').textContent = $('docName').title = doc.name;
  $('docInfo').textContent = `${doc.pages.length} ${doc.pages.length === 1 ? 'page' : 'pages'}, ${sizeText(p)}`
    + (waiting ? `. ${waiting} more ${waiting === 1 ? 'document' : 'documents'} waiting` : '');
}

function say(text, look) {
  $('message').textContent = text;
  $('message').className = look || '';
  $('message').hidden = !text;
}

// ---------- printing ----------

function print() {
  if (viaBrowser()) { sendToLocal(); return; }
  busy = true;
  say('Preparing…');
  update();
  tellWindows({
    cmd: 'print',
    options: {
      printer: $('printer').value,
      devmode,
      copies: copies(),
      collate: $('collate').checked,
      color: $('color').value === 'color',
      sides: $('sides').value,
      paper: +$('paper').value,
      tray: +$('tray').value,
      scale: $('scale').value,
      percent: percent(),
      dpi: +$('dpi').value,
      sheets,
    },
  });
}

let closing = null;
function finished(text, wait) {
  busy = false;
  say(text, 'good');
  update();
  $('go').disabled = true;
  if (!wait) return;
  closing = setTimeout(done, wait);
}
function done() {
  clearTimeout(closing);
  say('');
  tellWindows({ cmd: 'done' });
}

async function sendToLocal() {
  const dc = pipeline;
  const sending = doc;
  const to = localText();
  busy = true;
  update();
  try {
    say(`Sending to ${to}…`);
    const bytes = await (await fetch(`https://print-files.example/${sending.id}.pdf`)).arrayBuffer();
    dc.send(JSON.stringify({ kind: 'doc', id: sending.id, name: sending.name, size: bytes.byteLength }));
    for (let at = 0; at < bytes.byteLength; at += CHUNK) {
      if (dc.readyState !== 'open') throw new Error('the connection was lost');
      if (dc.bufferedAmount > MAX_BUFFERED) {
        await new Promise((resolve) => {
          const go = () => { clearTimeout(timer); dc.onbufferedamountlow = null; resolve(); };
          const timer = setTimeout(go, 1000);      // also notices a lost connection
          dc.onbufferedamountlow = go;
        });
        at -= CHUNK;
        continue;
      }
      dc.send(bytes.slice(at, at + CHUNK));
      say(`Sending to ${to}… ${Math.floor((at / bytes.byteLength) * 100)}%`);
    }
  } catch (e) {
    busy = false;
    say(`Could not send the document to ${to}: ${e.message}.`, 'bad');
    update();
  }
}

// ---------- messages from Windows ----------

const fromWindows = {
  remote: (m) => { remote = m.name; drawPlaces(); update(); },
  local: (m) => { found = m; drawPlaces(); update(); },
  printers: (m) => { printers = m.list; abilities = null; drawPrinters(); },
  abilities: (m) => {
    if (m.printer !== $('printer').value) return;
    if (m.devmode) devmode = m.devmode;
    showAbilities(m, !!m.devmode);
  },
  document: (m) => {
    clearTimeout(closing);
    doc = m;
    previews = {};
    asked = new Set();
    shown = 0;
    currentPage = 1;
    busy = false;
    $('cancel').textContent = 'Cancel';
    // Every document starts fresh here; the printer, color and sides are remembered.
    $('copies').value = 1;
    $('range').value = $('parity').value = 'all';
    $('custom').value = '';
    $('direction').value = $('scale').value = 'auto';
    $('perSheet').value = '1';
    $('reverse').checked = false;
    const same = samePaper();
    if (same) $('paper').value = same.id;
    say('');
    info(m.waiting);
    update();
  },
  waiting: (m) => info(m.count),
  empty: () => { doc = null; busy = false; info(); say(''); update(); },
  preview: (m) => {
    if (!doc || m.id !== doc.id) return;
    previews[m.page] = `https://print-files.example/${m.file}`;
    drawPreview();
  },
  progress: (m) => say(`Printing side ${m.done} of ${m.all}…`),
  printed: () => finished(`Sent to ${$('printer').value} on ${place === 'local' ? localText() : remote}.`, 2500),
  failed: (m) => { busy = false; say(`It did not print: ${m.text}`, 'bad'); update(); },
  problem: (m) => { busy = false; say(m.text, 'bad'); update(); },
  saved: (m) => say(`Saved as ${m.file}`, 'good'),
  locked: async () => { if (load('keep', false)) { hangUp(); waitForCall(); } else await makeNewLink(); },
};
host.addEventListener('message', (ev) => { const f = fromWindows[ev.data.kind]; if (f) f(ev.data); });

// ---------- the connection to the page where you sit ----------

let lastReady = 0;
let readyTimer = null;
const seen = new Set();        // calls already answered

function statusChanged() {}
function onConnected() {}      // the data channel opens a moment later; that is what counts here

function link() {
  const p = new URLSearchParams({ c: prettyCode(code) });
  if (server !== DEFAULT_SERVER) p.set('s', server);
  if (stun !== DEFAULT_STUN) p.set('u', stun);
  return `${page}#${p}`;
}

async function useLink(c) {
  code = c;
  save('code', load('keep', false) ? code : '');
  lastReady = 0;
  $('codeText').textContent = prettyCode(code);
  $('pageAddress').textContent = page.replace(/^https:\/\//, '');
  await openChannel();
}

async function makeNewLink() {
  hangUp();
  await useLink(newCode());
}

function hangUp() {
  if (pipeline && pipeline.readyState === 'open') pipeline.send(JSON.stringify({ kind: 'bye' }));
  const old = pc;
  pc = null;
  setTimeout(() => { if (old) old.close(); }, 500);    // time for the goodbye to arrive
  lost();
}

function lost() {
  pipeline = null;
  caller = null;
  if (busy && viaBrowser()) { busy = false; say('The connection was lost before the document arrived.', 'bad'); }
  drawPlaces();
  printerChanged();
}

function onChannelOpen() {
  if (!pipeline) waitForCall();
}

function onMessage(msg) {
  if (msg.kind === 'offer' && !seen.has(msg.s)) {
    seen.add(msg.s);
    answer(msg);
  }
}

// Say that this computer is waiting, so an open page calls right away.
function waitForCall() {
  setStatus('off', 'Not connected yet');
  clearTimeout(readyTimer);
  readyTimer = setTimeout(() => {
    if (pipeline) return;
    lastReady = Date.now();
    send({ kind: 'ready' }).catch(() => {});       // the page also keeps trying by itself
  }, Math.max(0, lastReady + READY_GAP_MS - Date.now()));
}

async function answer(msg) {
  clearTimeout(readyTimer);
  if (pipeline) lost();
  setStatus('busy', 'Connecting…');
  const gone = (conn) => { if (conn === pc) { closeConnection(); lost(); waitForCall(); } };
  const conn = newConnection(() => gone(conn));
  conn.addEventListener('datachannel', (ev) => {
    const dc = ev.channel;
    dc.bufferedAmountLowThreshold = MAX_BUFFERED / 4;
    dc.onmessage = (m) => { if (conn === pc) fromLocal(JSON.parse(m.data), dc, conn, gone); };
    dc.onclose = () => gone(conn);
  });
  try {
    await conn.setRemoteDescription({ type: 'offer', sdp: msg.sdp });
    await conn.setLocalDescription(await conn.createAnswer());
    await gathered(conn);
    if (conn === pc) await send({ kind: 'answer', s: msg.s, sdp: conn.localDescription.sdp });
  } catch (e) {
    if (conn === pc) setStatus('error', 'Could not connect: ' + e.message);
  }
}

function fromLocal(m, dc, conn, gone) {
  if (m.kind === 'hello') {
    pipeline = dc;
    caller = { name: String(m.name || ''), label: String(m.label || '') };
    dc.send(JSON.stringify({ kind: 'hello', name: remote }));
    // The page starts without a name on a computer that is wiped; give it the one known here.
    if (!caller.name && found.name) nameLocal(found.name);
    setStatus('live', `Connected to ${localText()}`);
    drawPlaces();
    if (!busy) drawPrinters();
  } else if (m.kind === 'name') {
    caller.name = String(m.name);
    if (caller.name) nameLocal(caller.name, true);
    setStatus('live', `Connected to ${localText()}`);
    drawPlaces();
    update();
  } else if (m.kind === 'got' && doc && m.id === doc.id) {
    finished(`Arrived at ${localText()}. Switch to the DeskHub Print page in the browser there to finish.`);
    $('cancel').textContent = 'Close';
  } else if (m.kind === 'bye') {
    gone(conn);
  }
}

function nameLocal(name, fromPage) {
  if (caller) {
    caller.name = name;
    if (!fromPage && pipeline) pipeline.send(JSON.stringify({ kind: 'name', name }));
  }
  if (found.key || !caller) found = { key: found.key, name, source: 'saved' };
  tellWindows({ cmd: 'name', key: found.key, name });
}

// ---------- window ----------

for (const b of document.querySelectorAll('.place')) {
  b.onclick = () => choosePlace(b.dataset.place);
  b.onkeydown = (ev) => {
    if (!/^Arrow/.test(ev.key)) return;
    ev.preventDefault();
    choosePlace(place === 'local' ? 'remote' : 'local');
    document.querySelector('.place[aria-checked=true]').focus();
  };
}
$('rename').onclick = () => {
  $('renameForm').hidden = !$('renameForm').hidden;
  $('renameIn').value = localName();
  $('renameIn').focus();
};
$('renameForm').onsubmit = (ev) => {
  ev.preventDefault();
  const name = $('renameIn').value.trim();
  if (name) nameLocal(name);
  $('renameForm').hidden = true;
  if (pipeline) setStatus('live', `Connected to ${localText()}`);
  drawPlaces();
  update();
};
$('printer').onchange = () => { save('printer-' + place, $('printer').value); printerChanged(); };
$('color').onchange = () => { save('color', $('color').value); update(); };
$('sides').onchange = () => { save('sides', $('sides').value); update(); };
$('range').onchange = () => {
  if ($('range').value === 'current' && sheets[shown]) [currentPage] = sheets[shown].pages;
  shown = 0;
  update();
  if ($('range').value === 'custom') $('custom').focus();
};
for (const id of ['copies', 'custom', 'percent']) $(id).oninput = update;
for (const id of ['collate', 'paper', 'direction', 'perSheet', 'scale', 'tray', 'dpi', 'parity', 'reverse']) $(id).onchange = update;
$('prev').onclick = () => { shown -= 1; drawPreview(); };
$('next').onclick = () => { shown += 1; drawPreview(); };
$('properties').onclick = () => tellWindows({ cmd: 'properties', printer: $('printer').value, devmode });
$('openPdf').onclick = () => tellWindows({ cmd: 'open' });
$('save').onclick = () => tellWindows({ cmd: 'save' });
$('cancel').onclick = () => { $('cancel').textContent = 'Cancel'; done(); };
$('go').onclick = print;
$('copyLink').onclick = async () => {
  await navigator.clipboard.writeText(link());
  $('copyLink').textContent = 'Copied';
  setTimeout(() => { $('copyLink').textContent = 'Copy print link'; }, 1500);
};
$('newLink').onclick = makeNewLink;
$('keep').checked = load('keep', false);
$('keep').onchange = (ev) => { save('keep', ev.target.checked); save('code', ev.target.checked ? code : ''); };
new ResizeObserver(() => drawPreview()).observe($('stage'));
document.addEventListener('keydown', (ev) => {
  if (ev.key === 'Escape' && !busy) $('cancel').click();
  if (ev.key === 'Enter' && !ev.target.closest('button, form, summary, select') && !$('go').disabled) $('go').click();
});

drawPlaces();
update();
tellWindows({ cmd: 'ready' });
useLink((load('keep', false) && load('code', '')) || newCode())
  .catch((e) => setStatus('error', 'Could not start: ' + e.message));
