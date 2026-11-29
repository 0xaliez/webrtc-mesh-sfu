#!/usr/bin/env bash
# topo.sh - routed lab: 2 routers (r1, r2), LAN-A, LAN-B, LAN-S, transit link
# Usage: sudo ./topo.sh        build the topology
#        sudo ./topo.sh down   remove it
set -euo pipefail

[ "$EUID" -eq 0 ] || { echo "Run with sudo"; exit 1; }

NS="r1 r2 sfu c1 c2 c3 c4 c5 c6"

if [ "${1:-}" = "down" ]; then
  for n in $NS; do ip netns del "$n" 2>/dev/null || true; done
  echo "Topology removed."
  exit 0
fi

# 1. Create namespaces
for n in $NS; do
  ip netns add "$n"
  ip -n "$n" link set lo up
done

# 2. Routers forward packets between their interfaces
for r in r1 r2; do
  ip netns exec "$r" sysctl -qw net.ipv4.ip_forward=1
done

# 3. LAN bridges live inside the routers
ip -n r1 link add br-a type bridge
ip -n r1 addr add 10.10.1.1/24 dev br-a
ip -n r1 link set br-a up

ip -n r2 link add br-b type bridge
ip -n r2 addr add 10.10.2.1/24 dev br-b
ip -n r2 link set br-b up

# 4. Transit link r1 <-> r2 (10.10.0.0/30)
ip link add t-r1 netns r1 type veth peer name t-r2 netns r2
ip -n r1 addr add 10.10.0.1/30 dev t-r1
ip -n r2 addr add 10.10.0.2/30 dev t-r2
ip -n r1 link set t-r1 up
ip -n r2 link set t-r2 up

# 5. Attach a client to a router bridge: attach <client> <router> <bridge> <ip> <gateway>
attach() {
  ip link add "$2-$1" netns "$2" type veth peer name eth0 netns "$1"
  ip -n "$2" link set "$2-$1" master "$3" up
  ip -n "$1" addr add "$4/24" dev eth0
  ip -n "$1" link set eth0 up
  ip -n "$1" route add default via "$5"
}

attach c1 r1 br-a 10.10.1.11 10.10.1.1
attach c2 r1 br-a 10.10.1.12 10.10.1.1
attach c3 r1 br-a 10.10.1.13 10.10.1.1
attach c4 r2 br-b 10.10.2.11 10.10.2.1
attach c5 r2 br-b 10.10.2.12 10.10.2.1
attach c6 r2 br-b 10.10.2.13 10.10.2.1

# 6. Server on LAN-S, directly on r2 (10.10.3.0/24)
ip link add r2-sfu netns r2 type veth peer name eth0 netns sfu
ip -n r2 addr add 10.10.3.1/24 dev r2-sfu
ip -n r2 link set r2-sfu up
ip -n sfu addr add 10.10.3.10/24 dev eth0
ip -n sfu link set eth0 up
ip -n sfu route add default via 10.10.3.1

# 7. Static routes between the routers
ip -n r1 route add 10.10.2.0/24 via 10.10.0.2
ip -n r1 route add 10.10.3.0/24 via 10.10.0.2
ip -n r2 route add 10.10.1.0/24 via 10.10.0.1

echo "Topology is up. Test with:"
echo "  sudo ip netns exec c1 traceroute -n 10.10.3.10"
