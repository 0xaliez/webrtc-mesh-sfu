// summarize.js - turn per-second client logs into tables
// Per client: median of the steady-state seconds. Per group: mean +/- SD across runs. Per-run lines are listed too.
// Usage: node summarize.js <root>
//   <root> holds one folder per group (N2, N3 ... or loss2, rtt100 ...), each holding run1, run2, ...
const fs = require('fs');
const path = require('path');

const root = process.argv[2] || 'results/mesh';
const mean = a => a.reduce((s, x) => s + x, 0) / a.length;
const sd = a => a.length < 2 ? 0 : Math.sqrt(a.reduce((s, x) => s + (x - mean(a)) ** 2, 0) / (a.length - 1));
const median = a => { const s = [...a].sort((x, y) => x - y); const m = s.length >> 1; return s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2; };
const fmt = a => mean(a).toFixed(1) + ' ± ' + sd(a).toFixed(1);
const opt = (a, d = 1) => a.every(x => x === 0) ? 'n/a' : mean(a).toFixed(d);   // n/a when a metric was not recorded

// steady state = seconds with the full group connected, skipping 10 s ramp-up and 2 s at the end
function steady(rows, want) {
  const mp = want && rows.some(r => r.peers === want) ? want : Math.max(...rows.map(r => r.peers));
  const full = rows.filter(r => r.peers === mp);
  let s = full.slice(10, -2);
  if (s.length < 5) s = full.slice(2, -2);
  if (s.length < 5) s = full;
  return s;
}

function cpuBusy(file) {   // vmstat: id (idle) is column 15; first line is the average since boot
  if (!fs.existsSync(file)) return null;
  const idle = fs.readFileSync(file, 'utf8').trim().split('\n')
    .map(l => l.trim().split(/\s+/).map(Number))
    .filter(c => c.length >= 17 && c.every(x => !isNaN(x)))
    .slice(1).map(c => 100 - c[14]);
  const st = idle.length > 30 ? idle.slice(15, -5) : idle;   // skip browser start-up and shutdown
  return st.length ? mean(st) : null;
}

function serverKbps(file) {   // server.txt: "rx_bytes tx_bytes" once per second; returns mean kbps in/out, steady part only
  if (!fs.existsSync(file)) return null;
  const v = fs.readFileSync(file, 'utf8').trim().split('\n').map(l => l.trim().split(/\s+/).map(Number)).filter(c => c.length === 2 && c.every(x => !isNaN(x)));
  const d = v.slice(1).map((c, i) => ({ in: (c[0] - v[i][0]) * 8 / 1000, out: (c[1] - v[i][1]) * 8 / 1000 }));
  const st = d.length > 30 ? d.slice(15, -5) : d;
  return st.length ? { in: mean(st.map(x => x.in)), out: mean(st.map(x => x.out)) } : null;
}

const ORDER = ['loss0', 'loss2', 'loss5', 'rtt20', 'rtt100', 'rtt200'];
const isGroup = d => fs.statSync(path.join(root, d)).isDirectory() &&
  fs.readdirSync(path.join(root, d)).some(x => /^run\d+$/.test(x));
const groups = fs.readdirSync(root).filter(isGroup);
if (groups.every(g => /^N\d+$/.test(g))) groups.sort((a, b) => a.slice(1) - b.slice(1));
else if (groups.every(g => ORDER.includes(g))) groups.sort((a, b) => ORDER.indexOf(a) - ORDER.indexOf(b));

const csv = ['group,runs,up_kbps_mean,up_kbps_sd,down_kbps_mean,down_kbps_sd,fps_mean,fps_sd,jitter_ms_mean,rtt_ms_mean,setup_ms_mean,lost_pkts_mean,cpu_busy_pct_mean,server_in_kbps,server_out_kbps'];
const runsCsv = ['group,run,up_kbps,down_kbps,fps,jitter_ms,rtt_ms,setup_ms,lost_pkts,cpu_busy_pct'];
console.log('group | runs | up kbps/client | down kbps/client | fps | jitter ms | RTT ms | setup ms | lost pkts | CPU busy % | server in/out kbps');

for (const g of groups) {
  const runs = fs.readdirSync(path.join(root, g)).filter(d => /^run\d+$/.test(d)).sort();
  const up = [], down = [], fps = [], jit = [], rtt = [], setup = [], lost = [], cpu = [], runLines = [], svIn = [], svOut = [];
  for (const run of runs) {
    const dir = path.join(root, g, run);
    const per = { up: [], down: [], fps: [], jit: [], rtt: [], setup: [], lost: [] };
    const jsons = fs.readdirSync(dir).filter(f => f.endsWith('.json'));
    for (const f of jsons) {
      const rows = JSON.parse(fs.readFileSync(path.join(dir, f), 'utf8'));
      if (!rows.length) continue;
      const s = steady(rows, jsons.length - 1);
      per.up.push(median(s.map(r => r.up_kbps)));
      per.down.push(median(s.map(r => r.down_kbps)));
      per.fps.push(median(s.map(r => r.fps)));
      per.jit.push(median(s.map(r => r.jitter_ms)));
      per.rtt.push(median(s.map(r => r.rtt_ms || 0)));
      per.setup.push(s[s.length - 1].setup_ms || 0);                      // slowest peer connection of this client
      per.lost.push(s[s.length - 1].packets_lost - s[0].packets_lost);    // packets lost during the window
    }
    if (!per.up.length) continue;
    const r = { up: mean(per.up), down: mean(per.down), fps: mean(per.fps), jit: mean(per.jit),
                rtt: mean(per.rtt), setup: mean(per.setup), lost: mean(per.lost) };   // one value per run
    up.push(r.up); down.push(r.down); fps.push(r.fps); jit.push(r.jit); rtt.push(r.rtt); setup.push(r.setup); lost.push(r.lost);
    const c = cpuBusy(path.join(dir, 'cpu.txt')); if (c !== null) cpu.push(c);
    const sv = serverKbps(path.join(dir, 'server.txt')); if (sv) { svIn.push(sv.in); svOut.push(sv.out); }
    runLines.push('    ' + run + ': up ' + r.up.toFixed(0) + ' kbps, fps ' + r.fps.toFixed(1) + ', jitter ' + r.jit.toFixed(1) +
                  ' ms, RTT ' + r.rtt.toFixed(0) + ' ms, setup ' + r.setup.toFixed(0) + ' ms, lost ' + r.lost.toFixed(0) +
                  ', CPU ' + (c === null ? 'n/a' : c.toFixed(0) + '%'));
    runsCsv.push([g, run, r.up.toFixed(1), r.down.toFixed(1), r.fps.toFixed(1), r.jit.toFixed(1), r.rtt.toFixed(1),
                  r.setup.toFixed(0), r.lost.toFixed(1), c === null ? '' : c.toFixed(0)].join(','));
  }
  if (!up.length) continue;
  const cpuTxt = cpu.length ? mean(cpu).toFixed(0) : 'n/a';
  console.log(g + ' | ' + up.length + ' | ' + fmt(up) + ' | ' + fmt(down) + ' | ' + fmt(fps) + ' | ' + mean(jit).toFixed(1) +
              ' | ' + opt(rtt) + ' | ' + opt(setup, 0) + ' | ' + mean(lost).toFixed(1) + ' | ' + cpuTxt +
              ' | ' + (svIn.length ? mean(svIn).toFixed(0) + '/' + mean(svOut).toFixed(0) : 'n/a'));
  runLines.forEach(l => console.log(l));
  csv.push([g, up.length, mean(up).toFixed(1), sd(up).toFixed(1), mean(down).toFixed(1), sd(down).toFixed(1),
            mean(fps).toFixed(1), sd(fps).toFixed(1), mean(jit).toFixed(1), opt(rtt), opt(setup, 0),
            mean(lost).toFixed(1), cpu.length ? mean(cpu).toFixed(0) : '',
            svIn.length ? mean(svIn).toFixed(0) : '', svOut.length ? mean(svOut).toFixed(0) : ''].join(','));
}
fs.writeFileSync(path.join(root, 'summary.csv'), csv.join('\n') + '\n');
fs.writeFileSync(path.join(root, 'runs.csv'), runsCsv.join('\n') + '\n');
console.log('saved ' + path.join(root, 'summary.csv') + ' and runs.csv');
