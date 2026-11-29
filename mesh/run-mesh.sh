#!/usr/bin/env bash
# run-mesh.sh - start N mesh clients, each inside its own network namespace
# Usage: ./run-mesh.sh <N> <seconds>      e.g. ./run-mesh.sh 3 30
# Needs: topo.sh already run, and the server running inside the sfu namespace.
N=${1:-3}
SECS=${2:-30}
if [ "${MODE:-mesh}" = sfu ]; then URL=http://sfu.localhost:8081/sfu.html; else URL=http://sfu.localhost:8080; fi   # *.localhost is a secure context; client.js maps it to the server IP
SERVER_IP=10.10.3.10

# alternate LANs so neighbouring clients sit on different sides of the routers
CLIENTS=(c1 c4 c2 c5 c3 c6)

OUT=${OUT:-out}
mkdir -p "$OUT"
for ((i = 0; i < N; i++)); do
  c=${CLIENTS[$i]}
  sudo ip netns exec "$c" sudo -u "$USER" env HOME="$HOME" OUT="$OUT" node client.js "$URL" "$SECS" "$c" "$SERVER_IP" &
  sleep 1
done
wait
echo "done; per-second data saved in out/"
