#!/usr/bin/env bash
# cond-sweep.sh - one group size under several impairment conditions, several runs each
# Usage: ./cond-sweep.sh <N> <runs> <seconds>     e.g. ./cond-sweep.sh 3 3 60   (about 25 minutes)
# Needs: topo.sh run, the server running in the sfu namespace.
N=${1:-3}
RUNS=${2:-3}
SECS=${3:-60}
ROOT=$(pwd)/results/${MODE:-mesh}-cond/N$N

# name:impair.sh arguments
CONDS=("loss0:clear" "loss2:loss 2" "loss5:loss 5" "rtt20:rtt 20" "rtt100:rtt 100" "rtt200:rtt 200")

trap 'sudo ./impair.sh clear > /dev/null' EXIT      # never leave impairment on

for entry in "${CONDS[@]}"; do
  name=${entry%%:*}
  args=${entry#*:}
  echo "=== condition $name ($args) ==="
  sudo ./impair.sh $args                              # unquoted on purpose: "loss 2" is two arguments
  mkdir -p "$ROOT/$name"
  # measured path quality for the report: 30 pings from c1 to the server, kept in ping.txt
  sudo ip netns exec c1 ping -c 30 -i 0.2 -q 10.10.3.10 | tee "$ROOT/$name/ping.txt" | tail -2
  for ((r = 1; r <= RUNS; r++)); do
    dir=$ROOT/$name/run$r
    mkdir -p "$dir"
    vmstat 1 > "$dir/cpu.txt" &
    VM=$!
    ./netlog.sh "$dir/server.txt" &
    NL=$!
    OUT="$dir" ./run-mesh.sh "$N" "$SECS"
    kill $VM $NL
    sleep 10
  done
done

sudo ./impair.sh clear
node summarize.js "$ROOT"
