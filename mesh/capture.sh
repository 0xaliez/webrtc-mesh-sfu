#!/usr/bin/env bash
# capture.sh <scenario> [N] - short N-client call (default 2: c1 and c4) with packet captures on the router interfaces
# Scenarios: mesh | sfu | mesh-loss | sfu-loss      (the -loss ones add 5% loss on every client link)
# Needs: topo.sh run. mesh: server.js running. sfu: LiveKit and sfu-server.js running.
# Output: captures/<scenario>-transit.pcapng and captures/<scenario>-server-link.pcapng (names get -n<N> when N is not 2)
SC=${1:?usage: ./capture.sh mesh|sfu|mesh-loss|sfu-loss}
N=${2:-2}
OUTD=$(pwd)/captures
mkdir -p "$OUTD"

case "$SC" in
  mesh|mesh-loss) MODE=mesh ;;
  sfu|sfu-loss)   MODE=sfu ;;
  *) echo "unknown scenario: $SC"; exit 1 ;;
esac

TAG=$SC
[ "$N" != 2 ] && TAG=$SC-n$N

sudo ./impair.sh clear > /dev/null
case "$SC" in *-loss) sudo ./impair.sh loss 5 ;; esac

# 1) transit link between the routers: client-to-client media in mesh, traffic from LAN-A to the far side in sfu
sudo ip netns exec r1 tcpdump -i t-r1 -U -w "$OUTD/$TAG-transit.pcap" > /dev/null 2>&1 &
# 2) server link: signaling to the server, and all the media in sfu mode
sudo ip netns exec r2 tcpdump -i r2-sfu -U -w "$OUTD/$TAG-server-link.pcap" > /dev/null 2>&1 &
sleep 2

MODE=$MODE OUT="$OUTD/$TAG-stats" ./run-mesh.sh "$N" 30

sleep 2
sudo pkill -INT tcpdump       # stop both captures cleanly
sleep 2
sudo ./impair.sh clear > /dev/null

# tcpdump writes .pcap; convert to .pcapng as the course asks
for f in "$OUTD"/"$TAG"-*.pcap; do
  editcap -F pcapng "$f" "${f%.pcap}.pcapng" && rm "$f"
done
sudo chown -R "$USER" "$OUTD"
ls -la "$OUTD"
