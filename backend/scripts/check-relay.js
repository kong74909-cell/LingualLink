// Checks the call relay for real. It asks the relay for two passwords, as a
// call does, then serves a page on this computer where two connections talk
// to each other through the relay only (direct connections turned off), once
// for each relay address. At the end it cancels the passwords, as hanging up
// does, and checks Cloudflare confirmed it.
//
//   npm run relay:check            then open http://127.0.0.1:8790
//
// The page is only reachable from this computer. The relay key never leaves
// the script; the page gets the two short-lived passwords.

import { createServer } from 'node:http';

import { loadConfig } from '../src/config.js';
import { createRelay } from '../src/relay.js';

const port = Number(process.argv[2] ?? 8790);
const relay = createRelay(loadConfig().relay);
if (relay.kind === 'none') {
  console.error('No relay is set up: put CLOUDFLARE_TURN_KEY_ID and CLOUDFLARE_TURN_KEY_API_TOKEN in backend/.env.');
  process.exit(1);
}

const { servers, passwords } = await relay.forCall(`relay-check-${Date.now()}`);
// Cancels each password once, however often it is called.
const release = () => relay.release(passwords.splice(0));
const people = servers.map((list) => list.find((s) => s.username));
if (people.some((p) => !p)) {
  await release();
  console.error('The relay did not give two passwords (see the message above).');
  process.exit(1);
}
console.log(`Relay: ${relay.kind}. Two passwords issued, one per person, for these addresses:`);
for (const url of [people[0].urls].flat()) console.log(`  ${url}`);

let finished = false;
async function finish(code, message) {
  if (finished) return;
  finished = true;
  await release();
  if (message) console.log(message);
  server.close();
  process.exit(code);
}

function readJson(req) {
  return new Promise((resolve, reject) => {
    let body = '';
    req.on('data', (chunk) => {
      body += chunk;
      if (body.length > 65536) reject(new Error('too large'));
    });
    req.on('end', () => {
      try {
        resolve(JSON.parse(body));
      } catch (error) {
        reject(error);
      }
    });
  });
}

const server = createServer(async (req, res) => {
  // Only this computer, by name or address: no other site can drive the page.
  if (![`127.0.0.1:${port}`, `localhost:${port}`].includes(req.headers.host)) {
    res.writeHead(403).end();
    return;
  }
  if (req.method === 'GET' && req.url === '/') {
    const data = JSON.stringify(people).replace(/</g, '\\u003c');
    res.writeHead(200, {
      'content-type': 'text/html; charset=utf-8',
      'cache-control': 'no-store',
      'content-security-policy': "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self'",
    });
    res.end(PAGE.replace('__PEOPLE__', data));
    return;
  }
  if (req.method === 'POST' && req.url === '/release') {
    const answers = await release();
    const cancelled = answers.filter(Boolean).length;
    console.log(`Hung up: Cloudflare confirmed ${cancelled} of ${answers.length} passwords cancelled.`);
    res.writeHead(200, { 'content-type': 'application/json' }).end(JSON.stringify({ asked: answers.length, cancelled }));
    return;
  }
  if (req.method === 'POST' && req.url === '/done') {
    const results = await readJson(req).catch(() => []);
    res.writeHead(204).end();
    for (const r of results) console.log(`${r.ok ? 'PASS' : 'FAIL'}  ${r.label}: ${r.detail}`);
    const passed = results.length > 0 && results.every((r) => r.ok);
    await finish(passed ? 0 : 1, passed ? 'Every relay check passed.' : 'Some relay checks failed.');
    return;
  }
  res.writeHead(404).end();
});

server.listen(port, '127.0.0.1', () => {
  console.log(`Open http://127.0.0.1:${port} in Chrome or Edge to run the check.`);
});
process.on('SIGINT', () => finish(130, 'Stopped: passwords cancelled.'));
setTimeout(() => finish(1, 'No result after 10 minutes: passwords cancelled.'), 10 * 60 * 1000).unref();

const PAGE = String.raw`<!doctype html>
<html lang="en">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>LinguaLink relay check</title>
<style>
  :root { color-scheme: light dark; font: 15px/1.5 system-ui, sans-serif; }
  body { max-width: 760px; margin: 32px auto; padding: 0 20px; }
  h1 { font-size: 24px; margin: 0 0 8px; }
  p { margin: 0 0 16px; color: GrayText; }
  table { width: 100%; border-collapse: collapse; }
  th, td { text-align: left; padding: 10px 8px; border-bottom: 1px solid #8884; vertical-align: top; }
  th { font-size: 13px; color: GrayText; font-weight: 600; }
  .pass { color: #16a34a; font-weight: 600; }
  .fail { color: #dc2626; font-weight: 600; }
  .wait { color: GrayText; }
  #summary { margin-top: 20px; font-weight: 600; color: CanvasText; }
  video { width: 160px; border-radius: 8px; background: #000; }
</style>
<h1>Call relay check</h1>
<p>Two connections on this page talk to each other <b>only through the relay</b>: direct connections are turned off.
Each relay address is tried in turn, sending a moving test picture and a message, using one password per person.
Then the passwords are cancelled, as when a call ends.</p>
<video id="seen" autoplay muted playsinline></video>
<table>
  <thead><tr><th>Check</th><th>Result</th><th>Details</th></tr></thead>
  <tbody id="rows"></tbody>
</table>
<p id="summary">Running…</p>
<script type="module">
const PEOPLE = __PEOPLE__;
const rows = document.getElementById('rows');
const seen = document.getElementById('seen');
const results = [];

function name(url) {
  const m = /^(turns?):[^:?]+:(\d+)(?:\?transport=(\w+))?/.exec(url);
  const how = m[1] === 'turns' ? 'TLS' : (m[3] ?? 'udp').toUpperCase();
  return how + ' on port ' + m[2] + (m[1] === 'turns' && m[2] === '443' ? ' (like HTTPS: strictest firewalls)' : '');
}

function picture() {
  const canvas = Object.assign(document.createElement('canvas'), { width: 320, height: 240 });
  const g = canvas.getContext('2d');
  let n = 0;
  setInterval(() => {
    g.fillStyle = 'hsl(' + (n * 9 % 360) + ' 70% 45%)';
    g.fillRect(0, 0, 320, 240);
    g.fillStyle = '#fff';
    g.font = 'bold 30px system-ui';
    g.fillText('LinguaLink ' + n++, 40, 130);
  }, 66);
  return canvas.captureStream(15);
}
const stream = picture();

function timeout(ms, what) {
  return new Promise((_, reject) => setTimeout(() => reject(new Error(what)), ms));
}

async function call(url, waitMs) {
  const config = (p) => ({
    iceTransportPolicy: 'relay',
    iceServers: [{ urls: [url], username: p.username, credential: p.credential }],
  });
  const a = new RTCPeerConnection(config(PEOPLE[0]));
  const b = new RTCPeerConnection(config(PEOPLE[1]));
  try {
    a.onicecandidate = (e) => e.candidate && b.addIceCandidate(e.candidate).catch(() => {});
    b.onicecandidate = (e) => e.candidate && a.addIceCandidate(e.candidate).catch(() => {});
    for (const track of stream.getTracks()) a.addTrack(track, stream);
    b.ontrack = (e) => { seen.srcObject = e.streams[0]; };
    const channel = a.createDataChannel('check');
    const message = new Promise((resolve) => {
      b.ondatachannel = (e) => { e.channel.onmessage = (m) => resolve(m.data); };
    });
    const started = performance.now();
    await a.setLocalDescription();
    await b.setRemoteDescription(a.localDescription);
    await b.setLocalDescription();
    await a.setRemoteDescription(b.localDescription);
    await Promise.race([
      new Promise((resolve) => { channel.onopen = resolve; }),
      timeout(waitMs, 'no connection within ' + waitMs / 1000 + ' s'),
    ]);
    const ms = Math.round(performance.now() - started);
    channel.send('Hello through the relay');
    const text = await Promise.race([message, timeout(5000, 'the message did not arrive')]);
    await new Promise((r) => setTimeout(r, 2500));

    const stats = await a.getStats();
    let pair;
    stats.forEach((s) => { if (s.type === 'transport' && s.selectedCandidatePairId) pair = stats.get(s.selectedCandidatePairId); });
    const mine = pair && stats.get(pair.localCandidateId);
    const theirs = pair && stats.get(pair.remoteCandidateId);
    let frames = 0;
    (await b.getStats()).forEach((s) => { if (s.type === 'inbound-rtp' && s.kind === 'video') frames = s.framesDecoded ?? 0; });
    const relayed = mine?.candidateType === 'relay' && theirs?.candidateType === 'relay';
    return {
      ok: relayed && frames > 0 && text === 'Hello through the relay',
      detail: 'connected in ' + ms + ' ms; path ' + mine?.candidateType + ' to ' + theirs?.candidateType +
        ' over ' + (mine?.relayProtocol ?? '?') + '; ' + frames + ' video frames and the message arrived',
    };
  } finally {
    a.close();
    b.close();
  }
}

function row(label, info = false) {
  const tr = rows.insertRow();
  tr.insertCell().textContent = label;
  const result = tr.insertCell();
  const detail = tr.insertCell();
  result.textContent = 'Running…';
  result.className = 'wait';
  return (ok, text) => {
    result.textContent = info ? 'Info' : ok ? 'Pass' : 'Fail';
    result.className = info ? 'wait' : ok ? 'pass' : 'fail';
    detail.textContent = text;
    results.push({ label, ok, detail: text });
  };
}

const urls = [PEOPLE[0].urls].flat().filter((u) => u.startsWith('turn'));
for (const url of urls) {
  const done = row(name(url));
  try {
    const r = await call(url, 15000);
    done(r.ok, r.detail);
  } catch (error) {
    done(false, error.message);
  }
}

// Hang up: the API cancels both passwords, and Cloudflare must confirm it.
const cancel = await (await fetch('/release', { method: 'POST' })).json();
row('Hang-up: both passwords cancelled')(cancel.asked === 2 && cancel.cancelled === 2,
  'Cloudflare confirmed ' + cancel.cancelled + ' of ' + cancel.asked);

// Information only: Cloudflare stops billing a cancelled password at once,
// but may accept it for a few more minutes. It expires within 4 hours.
await new Promise((r) => setTimeout(r, 5000));
const later = row('5 s after hang-up', true);
try {
  await call(urls[0], 10000);
  later(true, 'Cloudflare still accepted a cancelled password (it may for a few minutes; it is no longer billed)');
} catch {
  later(true, 'Cloudflare already refuses the cancelled password');
}

seen.hidden = true;
const passed = results.every((r) => r.ok);
document.getElementById('summary').textContent = passed
  ? 'Every check passed: calls can go through the relay.'
  : 'Some checks failed: see the table.';
window.relayCheck = results;
await fetch('/done', { method: 'POST', body: JSON.stringify(results) });
</script>
</html>`;
