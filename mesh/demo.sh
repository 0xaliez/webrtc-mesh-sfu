#!/usr/bin/env bash
# demo.sh - visible call: one browser window per client, each launched from its own namespace
# Usage: ./demo.sh <N> <seconds>      e.g. ./demo.sh 3 300
# Needs: topo.sh run, server running in the sfu namespace, and a desktop session.
N=${1:-3}
SECS=${2:-300}
URL=http://sfu.localhost:8080
SERVER_IP=10.10.3.10
CLIENTS=(c1 c4 c2 c5 c3 c6)

xhost +local: > /dev/null    # let processes inside the namespaces draw on this desktop

for ((i = 0; i < N; i++)); do
  c=${CLIENTS[$i]}
  pos="$(( (i % 2) * 710 )),$(( (i / 2) * 570 ))"    # tile windows in a 2-column grid
  sudo ip netns exec "$c" sudo -u "$USER" env HOME="$HOME" DISPLAY="$DISPLAY" HEADED=1 WINPOS="$pos" \
    node client.js "$URL" "$SECS" "$c" "$SERVER_IP" &
  sleep 2
done
wait
