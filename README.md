# WebRTC Group Calling: Mesh vs SFU over a Routed Network

Computer Networks project, FAST-NUCES Karachi, Fall 2026. Team: Ali (24K-0780), Hasheem (24K-0521).

This repository builds a routed lab inside one Ubuntu VM (2 routers, 3 LANs, Linux network namespaces), runs a group video call in two architectures (full **mesh** and a **LiveKit SFU**), applies controlled loss and delay with `tc netem`, and measures bandwidth, frame rate, jitter, RTT, setup time, CPU and server traffic, with packet captures taken at the routers.

Everything runs on one machine with no cloud account and no purchases. Architecture, addressing and ports are in `architecture.md`.

## 1. Repository layout

```
webrtc-lab/                      <- repository root
├── architecture.md              topology, addressing, ports, flows
├── topo.sh                      build / remove the routed topology
├── sfu/livekit.yaml             LiveKit server config
├── mesh/                        all scripts (the SFU runs from here too)
│   ├── server.js                mesh page + WebSocket signaling (port 8080)
│   ├── sfu-server.js            SFU page + LiveKit library + join tokens (port 8081)
│   ├── public/mesh.html         mesh call page (per-second stats log)
│   ├── public/sfu.html          SFU call page (LiveKit client, same stats log)
│   ├── client.js                one headless (or visible) call participant
│   ├── run-mesh.sh              start N clients, one per namespace
│   ├── sweep.sh                 scaling experiment (several group sizes)
│   ├── cond-sweep.sh            impairment experiment (6 conditions, fixed N)
│   ├── impair.sh                apply / clear / show loss and delay
│   ├── capture.sh               short call with packet captures
│   ├── demo.sh                  visible windows for the live demo
│   ├── demo-live.sh             interactive demo harness (routes, traceroute, live impairment, mode switch)
│   ├── netlog.sh                server byte counters (started by the sweeps)
│   ├── summarize.js             results tables (mean ± SD, per-run lines, CSV)
│   ├── results/
│   │   ├── mesh/  sfu/                   scaling results (N2 ... N6 / run1..run3)
│   │   ├── mesh-cond/N3/  sfu-cond/N3/   condition results (loss0 ... rtt200 / run1..run3)
│   │   └── archive/                      pilot and superseded batches (see section 9)
│   └── captures/                .pcapng files and their stats folders
└── README.md                    this file
```


Every command below is run from `~/webrtc-lab/mesh` unless it says otherwise.

## 2. Prerequisites (one time)

Tested on Ubuntu 22.04/24.04 in a VirtualBox VM with 4 vCPUs on a 4-core, 8-thread laptop (Intel i5-1035G1). Plug the laptop in and use the high-performance power mode, because results depend on CPU speed.

```
sudo apt update
sudo apt install -y iproute2 iperf3 tcpdump traceroute wireshark-common tshark x11-xserver-utils
curl -fsSL https://deb.nodesource.com/setup_20.x | sudo -E bash -
sudo apt install -y nodejs
curl -sSL https://get.livekit.io | bash          # LiveKit server (tested with 1.13.11)

cd ~/webrtc-lab/mesh
npm install ws playwright livekit-client
npx playwright install --with-deps chromium
```

Check that the kernel supports what we need: `sudo ip netns add t && sudo tc qdisc add dev lo root netem delay 10ms && sudo tc qdisc del dev lo root && sudo ip netns del t` should print nothing.

LiveKit config, `~/webrtc-lab/sfu/livekit.yaml`:
```
port: 7880
bind_addresses:
  - "0.0.0.0"
rtc:
  tcp_port: 7881
  udp_port: 7882
  use_external_ip: false
  node_ip: 10.10.3.10
keys:
  devkey: labsecret-0123456789-abcdefghijklmnop
```
The key and secret are throwaway lab values for a local setup only. They must match the constants at the top of `sfu-server.js`.

Make the scripts executable once: `chmod +x ../topo.sh *.sh`.

## 3. Step 1: bring the topology up

The namespaces vanish on reboot, so do this at the start of every session.
```
sudo ~/webrtc-lab/topo.sh              # build
sudo ~/webrtc-lab/topo.sh down         # remove everything (also use this if the build says "File exists")
```
Verify routing and keep screenshots of these (course evidence):
```
sudo ip netns exec r1 ip route
sudo ip netns exec r2 ip route
sudo ip netns exec c1 ping -c 3 10.10.2.11          # c1 to c4, across both routers
sudo ip netns exec c1 traceroute -n 10.10.3.10      # expect 10.10.1.1, 10.10.0.2, 10.10.3.10
```

## 4. Step 2: start the servers

Servers run **inside the sfu namespace**. Use one terminal per server and leave it open.

| Mode | Terminal A | Terminal B |
|---|---|---|
| Mesh | `sudo ip netns exec sfu node server.js` | not needed |
| SFU | `sudo ip netns exec sfu livekit-server --config ~/webrtc-lab/sfu/livekit.yaml` | `sudo ip netns exec sfu node sfu-server.js` |

Check from across the routers:
```
sudo ip netns exec c1 curl -I http://10.10.3.10:8080                      # mesh page, expect 200
sudo ip netns exec c1 curl http://10.10.3.10:7880                         # LiveKit, expect OK
sudo ip netns exec c1 curl -s "http://10.10.3.10:8081/token?identity=t"   # expect {"token":"eyJ..."}
```
Use another terminal for commands.

## 5. Step 3: run tests

**Always do a throwaway warm-up run first** (the first run after idle is heavier and skews results), and leave the VM alone while a sweep runs.

### 5.1 Single call: `run-mesh.sh`
```
./run-mesh.sh <N> <seconds>                  mesh, N clients
MODE=sfu ./run-mesh.sh <N> <seconds>         SFU, N clients
OUT=somefolder ./run-mesh.sh 3 30            choose the output folder (default: out/)
```
N is 1 to 6. Clients start in this order, one second apart: c1, c4, c2, c5, c3, c6 (so N=2 is c1 and c4, on different sides of the routers). Each client prints one summary line (peers, upload, download) and saves `<client>.json`, one row per second.

### 5.2 Scaling experiment: `sweep.sh`
```
./sweep.sh "<N values>" <runs per N> <seconds per run>        defaults: "2 3 4" 3 60
MODE=sfu ./sweep.sh "2 3 4 5 6" 3 60
```
Results go to `results/mesh/` (or `results/sfu/` with `MODE=sfu`), in `N<n>/run<r>/`. The script clears any impairment first, logs CPU (`vmstat`) and server counters per run, waits 10 s between runs, and prints the table at the end. Time for `"2 3 4 5 6" 3 60`: about 20 minutes.

### 5.3 Impairment experiment: `cond-sweep.sh`
```
./cond-sweep.sh <N> <runs> <seconds>                          defaults: 3 3 60
MODE=sfu ./cond-sweep.sh 3 3 60
```
Runs six conditions in this order: `loss0` (no impairment), `loss2`, `loss5` (2% and 5% loss), `rtt20`, `rtt100`, `rtt200` (RTT of one client link in ms). Results go to `results/mesh-cond/N3/<condition>/run<r>/` (or `results/sfu-cond/...`), each condition with a `ping.txt` of 30 pings from c1 to the server (the measured RTT). About 27 minutes. Impairment is always cleared on exit.

How the conditions are applied: `netem` on **both ends of every client access link** (`eth0` in the client namespace and the matching port in the router namespace). The server link stays clean. RTT X means X/2 ms of delay in each direction on each client link, so a client-to-client path in the mesh crosses two such links (measured RTT about 2X + 5 ms), while client-to-server in the SFU crosses one (about X + 5 ms). Loss rates are per link, so a mesh path sees about twice the label.

### 5.4 Manual impairment: `impair.sh`
```
sudo ./impair.sh loss <percent>      e.g. sudo ./impair.sh loss 5
sudo ./impair.sh rtt <ms>            e.g. sudo ./impair.sh rtt 100
sudo ./impair.sh show                list the active netem settings
sudo ./impair.sh clear               remove all impairment
```
Check it with `sudo ip netns exec c1 ping -c 3 10.10.3.10` (about 100 ms after `rtt 100`).

### 5.5 Packet captures: `capture.sh`
```
./capture.sh <scenario> [N]          scenario = mesh | sfu | mesh-loss | sfu-loss; N defaults to 2
./capture.sh sfu 4                   four clients (names get -n4)
```
The `-loss` scenarios add 5% loss on every client link. Each run writes, under `captures/`:
- `<scenario>-transit.pcapng`: R1's link to R2 (`t-r1`)
- `<scenario>-server-link.pcapng`: R2's link to the server (`r2-sfu`)
- `<scenario>-stats/`: the clients' per-second stats for that call

Mesh needs `server.js` running; SFU needs LiveKit and `sfu-server.js`. In Wireshark, enable Analyze, Enabled Protocols, `rtp_udp` so media is decoded as RTP. Useful filters: `http`, `websocket`, `tcp.port == 7880`, `stun`, `dtls`, `rtp`, `rtcp`. Statistics, RTP, RTP Streams shows packets, loss and jitter per stream. Command-line counts: `tshark -r <file> -o rtp.heuristic_rtp:TRUE -Y rtp | wc -l`.

### 5.6 Rebuild the tables: `summarize.js`
```
node summarize.js results/mesh
node summarize.js results/mesh-cond/N3
node summarize.js results/sfu
node summarize.js results/sfu-cond/N3
```
Prints one row per group (mean ± SD across runs), then one line per run, and writes `summary.csv` and `runs.csv` in the folder. The sweeps call it automatically.

## 6. Live demo: `demo.sh`

Opens one **visible** browser window per client, each launched from inside its own namespace, so the call crosses both routers. It needs a desktop session in the VM.
```
[MODE=mesh|sfu] [QUERY='?w=..&h=..&fps=..&kbps=..'] ./demo.sh <N> <seconds>
```

| Parameter | Values | Default | Meaning |
|---|---|---|---|
| `N` (1st argument) | 1 to 6 | 3 | Number of windows (clients), in the order c1, c4, c2, c5, c3, c6 |
| `seconds` (2nd argument) | any number | 300 | How long the windows stay open, then they close |
| `MODE` | `mesh`, `sfu` | `mesh` | `sfu` needs LiveKit and `sfu-server.js` running instead of `server.js` |
| `QUERY` | `?w=<px>&h=<px>&fps=<n>&kbps=<n>` | page defaults 256, 144, 10, 500 | Starting video settings, **mesh page only** (the SFU page has them fixed in `sfu.html`) |

Examples:
```
./demo.sh                                   3 mesh windows for 5 minutes
./demo.sh 4 600                             4 mesh windows for 10 minutes
MODE=sfu ./demo.sh 3 300                    3 SFU windows
QUERY='?w=320&h=180&fps=15&kbps=500' ./demo.sh 2 300     mesh with a larger picture
```
Windows are placed in a two-column grid. Each shows a tile for yourself and one per other participant (the fake camera is a moving stopwatch pattern), plus a live stats box. Mesh windows also have **Width, Height, FPS, Max kbps per stream** fields with an **Apply** button that changes the picture and the bitrate cap during the call.

Showing the effect of the network during the demo (second terminal while the windows are open):
```
sudo ./impair.sh loss 5         watch the lost-packet count and upload change
sudo ./impair.sh rtt 100        watch RTT in the stats box
sudo ./impair.sh clear
```
Demo windows are not used for measurements: visible windows add rendering load, and their bitrates are lower than the headless runs.

### 6.1 Interactive demo harness: `demo-live.sh`

One terminal that ties the demo together:
```
./demo-live.sh [N] [mesh|sfu]          defaults: 3 mesh
```
It first prints the routing tables of R1 and R2 (`ip route`) and two traceroutes (c1 to the server and c1 to c4, both across the routers), then opens the call windows (as `demo.sh` does) and shows a menu:

| Key | Action |
|---|---|
| 1 / 2 | 2% / 5% packet loss on every client link, applied live |
| 3 / 4 | RTT of 100 / 200 ms on every client link, applied live |
| 5 | Clear the impairment |
| 6 | Switch mode: closes the windows cleanly and reopens them in the other architecture (mesh to SFU or back), about 10 s |
| 7 | Show the routes and traceroutes again, plus the current impairment |
| q | Quit (windows closed, impairment cleared) |

Only one impairment is active at a time (a new choice replaces the previous one). The stats box in each window updates every second, so the effect of a keypress shows up in lost packets, upload, jitter and RTT. To switch modes, start **both** server sets first: `server.js` for the mesh, and LiveKit plus `sfu-server.js` for the SFU. The switch restarts the call; it does not move a running call from one architecture to the other.

## 7. What the results contain

Each run folder holds one `<client>.json` per participant (one row per second), `cpu.txt` (`vmstat 1`) and `server.txt` (the server's byte counters; empty of media in mesh mode). Condition runs add `ping.txt` per condition.

| Column | Meaning |
|---|---|
| up / down kbps | Video payload bitrate from `getStats()`, median of the steady-state seconds per client, then mean ± SD across runs |
| fps, jitter ms | Frame rate and jitter reported by the receiver |
| RTT ms | Round trip of the selected ICE pair: client to client in the mesh, client to server in the SFU |
| setup ms | Mesh: from creating the peer connection to ICE connected. SFU: from the start of `room.connect()` to ICE connected. **The two are not comparable** |
| lost pkts | Packets reported lost during the steady-state window, per client |
| CPU busy % | Whole VM from `vmstat` (steady part of the run); in SFU mode it includes LiveKit |
| server in/out kbps | Byte counters on the server's `eth0` (wire level, so higher than the payload bitrates: includes headers, RTCP and probing) |

Steady state = the seconds in which all N-1 peers were connected, skipping the first 10 s (bitrate ramp-up) and the last 2 s.

## 8. Fixed settings

Fake camera, 256x144, 10 fps, VP8, per-stream bitrate ceiling 500 kbps, simulcast off, no audio. Runs last 60 s, 3 runs per condition. The browser is started with fake-camera flags, with mDNS candidate hiding off (so peers on other LANs see real IPs), and loads the pages from `sfu.localhost`, which is mapped to 10.10.3.10 (a `.localhost` name is a secure context, which camera access needs).

## 9. About the result folders

- `results/mesh`, `results/mesh-cond/N3`, `results/sfu`, `results/sfu-cond/N3` are the final, single-session datasets used in the report.
- `results/archive/` holds pilot and superseded batches kept as evidence: the first sweep at 320x180 and 15 fps (the VM's CPU saturated at N=4, which is why the video was reduced), a mixed-session sweep, and two earlier condition batches (without the RTT and setup columns). They are not used for the final tables.
- The first SFU attempt was discarded: participants left in the room by abruptly closed browsers corrupted it. The clients now leave the room cleanly before closing.

## 10. Troubleshooting

| Symptom | Fix |
|---|---|
| `File exists` or namespace errors from `topo.sh` | `sudo ./topo.sh down`, then build again. After a reboot, always rebuild |
| `Cannot open network namespace "c1"` | The topology is not up |
| A client prints `no stats recorded` or `PAGE CRASHED` | Read the error line above it; check the right server is running for the mode, and that it answers the `curl` checks in section 4 |
| Clients report more peers than N-1 | Leftover browsers or room members: `sudo pkill -f client.js; sudo pkill -f ms-playwright; sudo pkill -f netlog.sh; sudo pkill vmstat`, restart LiveKit, wait 30 s |
| Results look degraded after an interrupted run | Impairment may be left on: `sudo ./impair.sh clear` |
| Port already in use (`EADDRINUSE`) | An old server is still running: `pkill node` |
| `xhost: command not found` (demo) | `sudo apt install x11-xserver-utils` |
| `console error: Tried to add a track for a participant that is not present` | Harmless race when clients close at the end of an SFU call |
| Large run-to-run differences at N >= 4 | The VM's CPU is the limit (see the report); plug in, close other apps, repeat |

Reboot checklist: topology (section 3), servers (section 4), warm-up run, then the test.
