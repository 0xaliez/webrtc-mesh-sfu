// server.js - signaling relay + static page server for the mesh call
// Run: node server.js   (listens on port 8080)
const http = require('http');
const fs = require('fs');
const path = require('path');
const { WebSocketServer } = require('ws');

const PORT = 8080;
const PUBLIC = path.join(__dirname, 'public');

const server = http.createServer((req, res) => {
  const urlPath = req.url.split('?')[0];
  if (urlPath === '/favicon.ico') { res.writeHead(204); return res.end(); }   // no icon; avoids a 404 in the console
  const file = urlPath === '/' ? '/mesh.html' : urlPath;
  const full = path.join(PUBLIC, path.normalize(file));
  if (!full.startsWith(PUBLIC)) { res.writeHead(403); return res.end(); }
  fs.readFile(full, (err, data) => {
    if (err) { res.writeHead(404); return res.end('not found'); }
    res.writeHead(200, { 'Content-Type': full.endsWith('.html') ? 'text/html' : 'text/plain' });
    res.end(data);
  });
});

const wss = new WebSocketServer({ server });
const clients = new Map();   // id -> websocket
let nextId = 1;

wss.on('connection', (ws) => {
  const id = 'p' + nextId++;
  clients.set(id, ws);
  // tell the newcomer who is already here; the newcomer sends the offers
  ws.send(JSON.stringify({ type: 'welcome', id, peers: [...clients.keys()].filter(k => k !== id) }));
  console.log(id, 'joined; total', clients.size);

  ws.on('message', (raw) => {
    let msg;
    try { msg = JSON.parse(raw); } catch { return; }
    const target = clients.get(msg.to);
    if (target && target.readyState === 1) {
      target.send(JSON.stringify({ ...msg, from: id }));   // relay as-is, stamped with sender
    }
  });

  ws.on('close', () => {
    clients.delete(id);
    for (const c of clients.values()) c.send(JSON.stringify({ type: 'peer-left', id }));
    console.log(id, 'left; total', clients.size);
  });
});

server.listen(PORT, '0.0.0.0', () => console.log('listening on port ' + PORT));
