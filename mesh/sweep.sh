#!/usr/bin/env bash
# sweep.sh - run the mesh for several group sizes, several runs each, then summarise
# Usage: ./sweep.sh "<N values>" <runs per N> <seconds per run>
# Example: ./sweep.sh "2 3 4" 3 60        (about 11 minutes)
NS=${1:-"2 3 4"}
RUNS=${2:-3}
SECS=${3:-60}
ROOT=$(pwd)/results/${MODE:-mesh}

sudo ./impair.sh clear > /dev/null 2>&1      # scaling runs must start on a clean network

for n in $NS; do
  for ((r = 1; r <= RUNS; r++)); do
    dir=$ROOT/N$n/run$r
    mkdir -p "$dir"
    echo "=== N=$n run $r ==="
    vmstat 1 > "$dir/cpu.txt" &      # log CPU once per second during the run
    VM=$!
    ./netlog.sh "$dir/server.txt" &
    NL=$!
    OUT="$dir" ./run-mesh.sh "$n" "$SECS"
    kill $VM $NL
    sleep 10                           # let browsers and sockets clean up
  done
done

node summarize.js "$ROOT"
