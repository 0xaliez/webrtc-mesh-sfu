// client.js - one headless mesh participant
// Usage: node client.js <url> <seconds> <label> [server-ip]
// Example: node client.js http://sfu.localhost:8080 30 c1 10.10.3.10
// A *.localhost name counts as a secure context, so camera access works; server-ip says where it really is.
const { chromium } = require('playwright');
const fs = require('fs');

const [url, secs, label, ip] = process.argv.slice(2);
const origin = new URL(url).origin;
const host = new URL(url).hostname;

(async () => {
  const headed = process.env.HEADED === '1';           // HEADED=1 shows a real window (demo mode)
  const browser = await chromium.launch({
    headless: !headed,
    args: [
      ...(headed ? ['--window-size=700,560', '--window-position=' + (process.env.WINPOS || '0,0')] : []),
      '--disable-gpu',   // no GPU in the VM
      ...(ip ? ['--host-resolver-rules=MAP ' + host + ' ' + ip] : []),
      '--use-fake-device-for-media-stream',
      '--use-fake-ui-for-media-stream',
      // plain-HTTP origin on a non-localhost IP is not a "secure context", so allow camera access explicitly
      '--unsafely-treat-insecure-origin-as-secure=' + origin,
      // expose real IPs in ICE candidates (mDNS names would not resolve across routers)
      '--disable-features=WebRtcHideLocalIpsWithMdns'
    ]
  });
  const page = await (await browser.newContext(headed ? { viewport: null } : {})).newPage();
  page.on('console', m => { if (m.type() === 'error') console.log(label, 'console error:', m.text()); });
  page.on('pageerror', e => console.log(label, 'PAGE CRASHED:', e.message));
  // stop cleanly when asked (demo-live.sh switching modes, or Ctrl+C): leave the room, close the browser
  const shutdown = async () => {
    try { await page.evaluate(() => window.leave ? window.leave() : null); } catch (e) {}
    try { await browser.close(); } catch (e) {}
    process.exit(0);
  };
  process.on('SIGTERM', shutdown);
  process.on('SIGINT', shutdown);
  await page.goto(url);

  await new Promise(r => setTimeout(r, Number(secs) * 1000));

  const rows = await page.evaluate(() => window.statsLog || []);
  await page.evaluate(() => window.leave ? window.leave() : null).catch(() => {});   // SFU page: leave the room cleanly
  await new Promise(r => setTimeout(r, 500));
  const outDir = process.env.OUT || 'out';
  fs.mkdirSync(outDir, { recursive: true });
  fs.writeFileSync(outDir + '/' + label + '.json', JSON.stringify(rows));
  if (!rows.length) {
    console.log(label + ': no stats recorded, the page did not start (see errors above)');
    await browser.close();
    return;
  }

  // steady state = seconds when the whole group was connected, skipping 10 s of bitrate ramp-up and 2 s at the end
  const maxPeers = Math.max(...rows.map(r => r.peers));
  let steady = rows.filter(r => r.peers === maxPeers).slice(10, -2);
  if (steady.length < 5) steady = rows.filter(r => r.peers === maxPeers).slice(2, -2);
  if (steady.length < 5) steady = rows.filter(r => r.peers === maxPeers);
  const avg = k => (steady.reduce((s, r) => s + r[k], 0) / steady.length).toFixed(0);
  console.log(label + ': peers=' + maxPeers + '  up=' + avg('up_kbps') + ' kbps  down=' + avg('down_kbps') +
              ' kbps  (' + steady.length + ' s averaged)');
  await browser.close();
})();
