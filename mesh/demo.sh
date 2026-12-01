#!/usr/bin/env bash
# demo.sh - visible call: one browser window per client, each launched from its own namespace
# Usage: [MODE=mesh|sfu] [QUERY='?w=..&h=..&fps=..&kbps=..'] ./demo.sh <N> <seconds>      e.g. ./demo.sh 3 300
#   N        number of windows, 1 to 6 (default 3);  seconds = how long the windows stay open (default 300)
#   MODE     mesh (default) or sfu; sfu needs LiveKit and sfu-server.js running instead of server.js
#   QUERY    starting video settings for the MESH page only (the SFU page has them fixed in sfu.html)
# Needs: topo.sh run, server running in the sfu namespace, and a desktop session.
N=${1:-3}
SECS=${2:-300}
if [ "${MODE:-mesh}" = sfu ]; then URL=http://sfu.localhost:8081/sfu.html; else URL="http://sfu.localhost:8080/${QUERY:-}"; fi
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
