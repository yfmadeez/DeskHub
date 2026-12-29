'use strict';
// End-to-end test of the remote mic on Windows, run by .github/workflows/windows.yml.
// The receiver is the real tray app (reached through its debugging port); the sender is Edge with a
// fake microphone that beeps. This script also stands in for the web page's host and for the ntfy
// server, which refuses messages from GitHub's machines.
const http = require('http');
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright-core');
const assert = require('assert');

const listeners = {};
let refusing = false;
http.createServer((req, res) => {
  const url = new URL(req.url, 'http://localhost');
  res.setHeader('Access-Control-Allow-Origin', '*');
  if (url.pathname.startsWith('/mic/')) {
    const file = path.join(__dirname, '..', 'mic', url.pathname.slice('/mic/'.length) || 'index.html');
    res.setHeader('Content-Type', { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css' }[path.extname(file)]);
    res.end(fs.readFileSync(file));
  } else if (req.method === 'POST' && refusing) {
    res.writeHead(403).end();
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

const text = (p) => p.textContent('#status');
async function until(p, re, ms = 30000) {
  for (const end = Date.now() + ms; Date.now() < end; await p.waitForTimeout(200)) if (re.test(await text(p))) return;
  throw new Error(`Expected ${re}, but the page says: ${await text(p)}`);
}
async function loudest(p) {
  let max = 0;
  for (let i = 0; i < 30; i++, await p.waitForTimeout(100)) max = Math.max(max, parseFloat(await p.evaluate(() => $('level').style.width)) || 0);
  return max;
}

(async () => {
  const app = await chromium.connectOverCDP('http://127.0.0.1:9333');
  const receiver = app.contexts()[0].pages()[0];
  await until(receiver, /Ready/, 90000);  // it retries once a minute if it was started before this script
  console.log('Outputs:', await receiver.$$eval('#outSelect option', (o) => o.map((x) => x.label)));
  const link = await receiver.evaluate(() => link());

  const edge = await chromium.launch({ channel: 'msedge', args: ['--use-fake-device-for-media-stream', '--use-fake-ui-for-media-stream'] });
  const sender = await edge.newPage();
  await sender.goto(link);
  await sender.click('#connect');
  await until(sender, /mic is live/);
  await until(receiver, /^Connected/);
  console.log('Receiver:', await text(receiver));
  assert(await loudest(receiver) > 5, 'the receiver hears the mic');
  await sender.click('#mute');
  await sender.waitForTimeout(1000);
  assert(await loudest(receiver) <= 2, 'mute is silent');
  await sender.click('#mute');

  await receiver.evaluate(() => makeNewLink());
  await until(sender, /ended the connection/);
  assert.notStrictEqual(await receiver.evaluate(() => link()), link);

  // The same again on a network where the pairing server refuses everything: with a reply code
  refusing = true;
  const page2 = await edge.newPage();
  const copied = await receiver.evaluate(() => linkWithOffer());
  assert.strictEqual(await receiver.evaluate(() => linkWithOffer()), copied, 'copying again keeps the link that is already open elsewhere');
  await page2.goto(copied);
  await page2.click('#connect');
  await until(page2, /One more step/);
  // The app finds the code in the Windows clipboard, and ignores other text there
  const { execFileSync } = require('child_process');
  const setClipboard = (t) => execFileSync('powershell', ['-NoProfile', '-Command', `Set-Clipboard -Value '${t}'`]);
  setClipboard('QUJD'.repeat(100));
  await receiver.waitForTimeout(1500);
  assert(/^Ready/.test(await text(receiver)), 'other text in the clipboard is ignored');
  setClipboard(await page2.inputValue('#replyCode'));
  await until(page2, /mic is live/);
  await until(receiver, /^Connected/);
  assert(await loudest(receiver) > 5, 'the receiver hears the mic after pairing with a reply code');
  await receiver.evaluate(() => makeNewLink());
  await until(page2, /ended the connection/);
  const log = (await receiver.evaluate(() => logLines.join('\n'))) + (await page2.evaluate(() => logLines.join('\n')));
  console.log(log);
  assert(/reply code: found in the clipboard[^]*reply code: accepted/.test(log), 'the debug log follows the pairing');
  assert(!/\d+\.\d+\.\d+\.\d+|deskhub-[0-9a-f]{6}/.test(log), 'the debug log has no addresses or topic');
  console.log('OK');
  process.exit(0);
})().catch((e) => { console.error(e); process.exit(1); });
