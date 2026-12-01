# Architecture Diagram and Addressing Plan

**Project:** WebRTC Group Calling: Mesh vs SFU Architecture and Bandwidth Scaling over a Routed Network  
**Team:** Ali (24K-0780), Hasheem (24K-0521)

All nodes are Linux network namespaces on one Ubuntu VM, built by `topo.sh`. Two namespaces (`r1`, `r2`) act as IP routers with forwarding enabled. Routing is static.

## 1. Topology

```
   LAN-A 10.10.1.0/24                  Transit 10.10.0.0/30                 LAN-S 10.10.3.0/24
 c1 .11   c2 .12   c3 .13                                                     sfu  .10
   \        |        /                                                          |
    [ br-a (bridge in r1) ]                                                      |
              |                                                                  |
         R1 (r1) ---- t-r1 10.10.0.1 ========= 10.10.0.2 t-r2 ---- R2 (r2) -- r2-sfu 10.10.3.1
        br-a 10.10.1.1                                                |
                                                                      | br-b 10.10.2.1
                                                          [ br-b (bridge in r2) ]
                                                            /        |        \
                                                        c4 .11    c5 .12    c6 .13
                                                         LAN-B 10.10.2.0/24
```

## 2. Subnets

| Subnet | Name | Gateway | Members |
|---|---|---|---|
| 10.10.1.0/24 | LAN-A | 10.10.1.1 (R1) | c1, c2, c3 |
| 10.10.2.0/24 | LAN-B | 10.10.2.1 (R2) | c4, c5, c6 |
| 10.10.3.0/24 | LAN-S | 10.10.3.1 (R2) | sfu |
| 10.10.0.0/30 | Transit | n/a | R1 (.1), R2 (.2) |

## 3. Devices and addresses

| Node | Namespace | Interface | Address | Role |
|---|---|---|---|---|
| R1 | r1 | br-a | 10.10.1.1/24 | Router, gateway for LAN-A (bridge joins r1-c1..r1-c3) |
| R1 | r1 | t-r1 | 10.10.0.1/30 | Link to R2 |
| R2 | r2 | t-r2 | 10.10.0.2/30 | Link to R1 |
| R2 | r2 | br-b | 10.10.2.1/24 | Router, gateway for LAN-B (bridge joins r2-c4..r2-c6) |
| R2 | r2 | r2-sfu | 10.10.3.1/24 | Router, gateway for LAN-S |
| c1, c2, c3 | c1..c3 | eth0 | 10.10.1.11, .12, .13 | Clients (default route via 10.10.1.1) |
| c4, c5, c6 | c4..c6 | eth0 | 10.10.2.11, .12, .13 | Clients (default route via 10.10.2.1) |
| sfu | sfu | eth0 | 10.10.3.10/24 | Signaling/web servers and LiveKit SFU (default route via 10.10.3.1) |

## 4. Routing

| Router | Destination | Next hop |
|---|---|---|
| R1 | 10.10.2.0/24 | 10.10.0.2 |
| R1 | 10.10.3.0/24 | 10.10.0.2 |
| R2 | 10.10.1.0/24 | 10.10.0.1 |

Directly connected networks are added automatically. Evidence: `ip route` on r1 and r2, and `traceroute -n 10.10.3.10` from c1 (hops 10.10.1.1, 10.10.0.2, 10.10.3.10).

## 5. Ports and services (all on the sfu node, 10.10.3.10)

| Port | Protocol | Service | Used in |
|---|---|---|---|
| 8080 | TCP | Mesh page and WebSocket signaling (`server.js`) | Mesh |
| 8081 | TCP | SFU page, LiveKit client library and join tokens (`sfu-server.js`) | SFU |
| 7880 | TCP | LiveKit signaling (WebSocket) | SFU |
| 7881 | TCP | LiveKit ICE/TCP fallback | SFU |
| 7882 | UDP | LiveKit media (single multiplexed port) | SFU |
| ephemeral | UDP | Peer-to-peer media, ICE checks (STUN) and DTLS between clients | Mesh |

No STUN/TURN server is deployed: all addresses are directly reachable, so ICE uses host candidates. Clients load pages from `sfu.localhost`, which the browser is told to resolve to 10.10.3.10 (a `.localhost` name counts as a secure context, which camera access requires).

## 6. Communication flows

**Mesh mode**
1. Each client fetches the page: HTTP, client to 10.10.3.10:8080.
2. Each client opens a WebSocket to 10.10.3.10:8080. The server relays SDP offers/answers and ICE candidates between clients (signaling only, no media).
3. Client pairs run ICE checks (STUN over UDP), a DTLS handshake, then exchange SRTP/RTCP **directly**, for example c1 (10.10.1.11) to c4 (10.10.2.11) across R1, the transit link and R2. Each client sends N-1 streams.

**SFU mode**
1. Each client fetches the page and a join token: HTTP, client to 10.10.3.10:8081.
2. Each client opens a WebSocket to LiveKit, 10.10.3.10:7880, and joins room `lab`.
3. ICE (STUN), DTLS and SRTP/RTCP run between each client and 10.10.3.10:7882/udp. Each client sends **one** stream; the SFU forwards it to the other N-1 clients.

## 7. Media and experiment settings

Fake camera, 256x144 at 10 fps, VP8, bitrate ceiling 500 kbps per stream, simulcast off (same in both modes). Group sizes N = 2 to 6. Runs of 60 s, 3 runs per condition, steady-state window after 10 s ramp-up.

## 8. Impairment points

`tc netem` is applied on both ends of every client access link: `eth0` in the client namespace and the matching port in the router namespace (`r1-c1`..`r1-c3`, `r2-c4`..`r2-c6`). Loss levels 0, 2 and 5%; RTT levels 20, 100 and 200 ms (half the RTT in each direction on each client link). The server link (`r2-sfu`) stays unimpaired. A mesh path between two clients therefore crosses two impaired links, while a client-to-SFU path crosses one.

## 9. Measurement and capture points

| What | Where | Tool |
|---|---|---|
| Per-client bitrate, loss, jitter, fps, RTT, setup time | In each browser | WebRTC `getStats()` (one row per second) |
| CPU | Whole VM | `vmstat 1` |
| Server ingress/egress | `eth0` in the sfu namespace | interface byte counters (`netlog.sh`) |
| Packet captures | `t-r1` (transit link) and `r2-sfu` (server link) | `tcpdump`, converted to `.pcapng` |
