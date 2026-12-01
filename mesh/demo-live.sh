#!/usr/bin/env bash
# demo-live.sh [N] [mesh|sfu] - interactive demo harness
#   1. prints the routing tables of R1 and R2 and two traceroutes across the routers
#   2. opens N call windows (demo.sh) in the chosen mode
#   3. menu: live packet loss / delay, clear, switch between mesh and SFU, show routes again
# Needs: topo.sh run; server.js (mesh) and LiveKit + sfu-server.js (SFU) running in the sfu namespace.
# Both server sets must be running to switch modes.
N=${1:-3}
MODE=${2:-mesh}
cd "$(dirname "$0")"

show_network() {
  echo; echo "=== Routing table of R1 (ip route) ==="; sudo ip netns exec r1 ip route
  echo; echo "=== Routing table of R2 (ip route) ==="; sudo ip netns exec r2 ip route
  echo; echo "=== traceroute c1 -> sfu 10.10.3.10 (expect 10.10.1.1, 10.10.0.2, 10.10.3.10) ==="
  sudo ip netns exec c1 traceroute -n -w 1 10.10.3.10
  echo; echo "=== traceroute c1 -> c4 10.10.2.11 (expect 10.10.1.1, 10.10.0.2, 10.10.2.11) ==="
  sudo ip netns exec c1 traceroute -n -w 1 10.10.2.11
  echo; echo "=== impairment on c1's link ==="
  sudo ip netns exec c1 tc qdisc show dev eth0 | head -1
}

start_call() {
  MODE=$MODE ./demo.sh "$N" 3600 > /dev/null 2>&1 &
  DEMO_PID=$!
}

stop_call() {
  sudo pkill -TERM -f "node client.js" 2> /dev/null     # clients leave the room and close cleanly
  sleep 5
  [ -n "$DEMO_PID" ] && kill "$DEMO_PID" 2> /dev/null
}

cleanup() {
  echo; echo "closing windows and clearing impairment..."
  stop_call
  sudo ./impair.sh clear > /dev/null
}
trap cleanup EXIT

sudo ./impair.sh clear > /dev/null
show_network
echo; echo "opening $N windows in $MODE mode..."
start_call

while true; do
  if [ "$MODE" = mesh ]; then OTHER=sfu; else OTHER=mesh; fi
  echo
  echo "[$MODE mode, $N clients]"
  echo " 1) loss 2%   2) loss 5%   3) RTT 100 ms   4) RTT 200 ms   5) clear impairment"
  echo " 6) switch to $OTHER   7) show routes + traceroute   q) quit"
  read -r -n1 -p "> " key; echo
  case "$key" in
    1) sudo ./impair.sh loss 2 ;;
    2) sudo ./impair.sh loss 5 ;;
    3) sudo ./impair.sh rtt 100 ;;
    4) sudo ./impair.sh rtt 200 ;;
    5) sudo ./impair.sh clear ;;
    6) stop_call; MODE=$OTHER; start_call; echo "restarted in $MODE mode; windows reopen in a few seconds" ;;
    7) show_network ;;
    q|Q) break ;;
    *) echo "unknown key" ;;
  esac
done
