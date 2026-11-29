#!/usr/bin/env bash
# netlog.sh <outfile> - log the sfu namespace's interface counters once per second ("rx_bytes tx_bytes")
# rx = traffic into the server (ingress), tx = traffic out of the server (egress). Stopped by the sweep scripts.
OUTF=${1:-server.txt}
while true; do
  echo "$(sudo ip netns exec sfu cat /sys/class/net/eth0/statistics/rx_bytes) $(sudo ip netns exec sfu cat /sys/class/net/eth0/statistics/tx_bytes)" >> "$OUTF"
  sleep 1
done
