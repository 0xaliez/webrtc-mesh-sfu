#!/usr/bin/env bash
# impair.sh - apply or clear network impairment on every client access link (both ends of each link)
# Usage: sudo ./impair.sh loss <percent>   e.g. sudo ./impair.sh loss 2
#        sudo ./impair.sh rtt <ms>         e.g. sudo ./impair.sh rtt 100  (RTT of one access link)
#        sudo ./impair.sh clear
#        sudo ./impair.sh show
# RTT is split evenly: X/2 ms of delay in each direction on each client's access link, so the
# client-to-client path crosses two such links in both architectures (mesh and SFU).
[ "$EUID" -eq 0 ] || { echo "Run with sudo"; exit 1; }

MODE=$1
VAL=$2
declare -A ROUTER=([c1]=r1 [c2]=r1 [c3]=r1 [c4]=r2 [c5]=r2 [c6]=r2)

case "$MODE" in
  loss)  NETEM="loss ${VAL}%" ;;
  rtt)   NETEM="delay $(awk "BEGIN{print $VAL/2}")ms" ;;
  clear|show) ;;
  *) echo "usage: sudo ./impair.sh loss <percent> | rtt <ms> | clear | show"; exit 1 ;;
esac

for c in c1 c2 c3 c4 c5 c6; do
  r=${ROUTER[$c]}
  case "$MODE" in
    clear)
      ip netns exec "$c" tc qdisc del dev eth0 root 2>/dev/null
      ip netns exec "$r" tc qdisc del dev "$r-$c" root 2>/dev/null
      ;;
    show)
      echo "$c eth0:      $(ip netns exec "$c" tc qdisc show dev eth0 | head -1)"
      echo "$r-$c: $(ip netns exec "$r" tc qdisc show dev "$r-$c" | head -1)"
      ;;
    *)
      ip netns exec "$c" tc qdisc replace dev eth0 root netem limit 5000 $NETEM
      ip netns exec "$r" tc qdisc replace dev "$r-$c" root netem limit 5000 $NETEM
      ;;
  esac
done
echo "impairment: ${MODE} ${VAL}"
