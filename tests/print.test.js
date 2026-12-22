'use strict';
// End-to-end test of printing on Windows, run by .github/workflows/print.yml, which has just printed a
// three-page document to the "DeskHub" printer. The print window is the real app (reached through its
// debugging port); the computer you sit at is Edge. This script also stands in for the web page's host
// and for the ntfy server, which refuses messages from GitHub's machines.
const http = require('http');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { chromium } = require('playwright-core');
const assert = require('assert');

const listeners = {};
http.createServer((req, res) => {
  const url = new URL(req.url, 'http://localhost');
  res.setHeader('Access-Control-Allow-Origin', '*');
  if (/^\/(mic|print)\//.test(url.pathname)) {
    const file = path.join(__dirname, '..', url.pathname.endsWith('/') ? `${url.pathname}index.html` : url.pathname);
    res.setHeader('Content-Type', { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css' }[path.extname(file)]);
    res.end(fs.readFileSync(file));
  } else if (req.method === 'POST') {
    let body = '';
    req.on('data', (d) => { body += d; });
    req.on('end', () => {
      for (const l of listeners[url.pathname] || []) l.write(`data: ${JSON.stringify({ event: 'message', message: body })}\n\n`);
      res.end();
    });
  } else {
    const topic = url.pathname.replace(/\/sse$/, '');
    (listeners[topic] = listeners[topic] || []).push(res);
    res.setHeader('Content-Type', 'text/event-stream');
    res.write('event: open\ndata: {"event":"open"}\n\n');
  }
}).listen(8080);

const shots = process.env.SHOTS;
async function until(p, id, re, ms = 30000) {
  let text = '';
  for (const end = Date.now() + ms; Date.now() < end; await p.waitForTimeout(200)) {
    text = await p.textContent(`#${id}`);
    if (re.test(text)) return;
  }
  throw new Error(`Expected ${re} in #${id}, but it says "${text}". Message: "${await p.textContent('#message').catch(() => '')}"`);
}

(async () => {
  const app = await chromium.connectOverCDP('http://127.0.0.1:9334');
  const win = app.contexts()[0].pages()[0];
  win.on('pageerror', (e) => console.log('Window error:', e));
  await until(win, 'docName', /^Test order\.docx$/);
  assert.match(await win.textContent('#docInfo'), /^3 pages/);
  assert.strictEqual((await win.textContent('#remoteName')).toLowerCase(), os.hostname().toLowerCase());
  assert.strictEqual(await win.textContent('#localName'), 'Front desk');    // from AnyDesk's log

  // On this computer's own printer: two pages on a side, so three pages become two sides
  await win.click('#placeRemote');
  await win.selectOption('#printer', 'Test Printer');
  await win.waitForFunction(() => !document.getElementById('go').disabled);
  await win.waitForFunction(() => { const i = document.querySelector('#sheet img'); return i && i.naturalWidth > 0; });
  await win.screenshot({ path: `${shots}/remote.png` });
  await win.click('#more summary');
  await win.selectOption('#perSheet', '2');
  assert.match(await win.textContent('#pageLabel'), /1 of 2/);
  await win.click('#go');
  await until(win, 'message', /^Sent to Test Printer/, 90000);
  await until(win, 'docName', /^Second document$/);     // the next one in line, printed meanwhile
  console.log('Printed here');

  // On the computer you sit at
  await win.click('#placeLocal');
  await win.selectOption('#printer', { index: 0 });
  await until(win, 'status', /Not connected/, 90000);
  const link = await win.evaluate(() => link());
  const edge = await chromium.launch({ channel: 'msedge', headless: false });
  const there = await edge.newPage();
  await there.goto(link);
  await until(there, 'status', /^Connected to/);
  await there.waitForFunction(() => document.getElementById('nameIn').value === 'Front desk');
  await there.fill('#nameIn', 'KIOSK-12');
  await there.press('#nameIn', 'Tab');
  await until(win, 'localName', /^KIOSK-12$/);
  await win.click('#go');
  await until(win, 'message', /^Arrived at KIOSK-12/);
  assert.strictEqual(await there.textContent('#docs .title'), 'Second document');
  await win.screenshot({ path: `${shots}/local.png` });
  console.log('Arrived there');
  await win.click('#cancel');
  await until(win, 'docName', /^DeskHub Print$/);
  await win.evaluate(() => makeNewLink());
  await until(there, 'status', /ended the connection/);
  console.log('OK');
  process.exit(0);
})().catch((e) => { console.error(e); process.exit(1); });
