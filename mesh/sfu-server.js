// sfu-server.js - web server for the SFU call page (port 8081)
// Serves public/sfu.html, the LiveKit browser library (the namespaces have no internet), and join tokens.
// Run: sudo ip netns exec sfu node sfu-server.js      (LiveKit itself must also be running)
const http = require('http');
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

const PORT = 8081;
const API_KEY = 'devkey';
const API_SECRET = 'labsecret-0123456789-abcdefghijklmnop';   // must match keys: in livekit.yaml
const ROOM = 'lab';
const PUBLIC = path.join(__dirname, 'public');
const LIB = path.join(__dirname, 'node_modules', 'livekit-client', 'dist', 'livekit-client.umd.js');

const b64 = o => Buffer.from(typeof o === 'string' ? o : JSON.stringify(o)).toString('base64url');

function makeToken(identity) {   // LiveKit access token = HS256 JWT with a "video" grant
  const now = Math.floor(Date.now() / 1000);
  const head = b64({ alg: 'HS256', typ: 'JWT' });
  const body = b64({
    iss: API_KEY, sub: identity, name: identity, nbf: now - 10, exp: now + 3600,
    video: { roomJoin: true, room: ROOM, canPublish: true, canSubscribe: true }
  });
  const sig = crypto.createHmac('sha256', API_SECRET).update(head + '.' + body).digest('base64url');
  return head + '.' + body + '.' + sig;
}

const server = http.createServer((req, res) => {
  const url = new URL(req.url, 'http://x');
  if (url.pathname === '/favicon.ico') { res.writeHead(204); return res.end(); }
  if (url.pathname === '/token') {
    const identity = url.searchParams.get('identity') || 'u' + Math.random().toString(36).slice(2, 8);
    res.writeHead(200, { 'Content-Type': 'application/json' });
    return res.end(JSON.stringify({ token: makeToken(identity) }));
  }
  const file = url.pathname === '/livekit-client.umd.js' ? LIB
    : path.join(PUBLIC, path.normalize(url.pathname === '/' ? '/sfu.html' : url.pathname));
  if (file !== LIB && !file.startsWith(PUBLIC)) { res.writeHead(403); return res.end(); }
  fs.readFile(file, (err, data) => {
    if (err) { res.writeHead(404); return res.end('not found'); }
    res.writeHead(200, { 'Content-Type': file.endsWith('.html') ? 'text/html' : 'application/javascript' });
    res.end(data);
  });
});

server.listen(PORT, '0.0.0.0', () => console.log('sfu page + token server on port ' + PORT));
