#!/usr/bin/env bash
# Is this a working pair? Takes each node out of the balancer for a moment, and puts it back.
cd "$(dirname "$0")" || exit 1
url=http://app1.lab.local:8008/portal/api/info; jar=$(mktemp); n=0
row() { printf '%-5s %s\n' "$1" "$2"; [ "$1" = OK ] || n=$((n+1)); }
ask() { curl -s -m 8 -b "$jar" -c "$jar" $url | jq -r "$1" 2>/dev/null; }
if ./traffic.sh 1 | grep -q Ok && ./traffic.sh 2 | grep -q Ok; then row OK "the balancer uses both nodes"; else row OPEN "the balancer uses both nodes"; fi
[ "$(for _ in 1 2 3 4 5 6; do ask .node; done | sort -u | wc -l)" = 1 ] && row OK "a visitor stays on one node" || row OPEN "a visitor stays on one node"
good=yes
for k in 1 2; do
  : > "$jar"; ./traffic.sh $((3 - k)) out > /dev/null; ask .visits > /dev/null; before=$(ask .visits)
  ./traffic.sh $((3 - k)) in > /dev/null; ./traffic.sh $k out > /dev/null; after=$(ask .visits); ./traffic.sh $k in > /dev/null
  [ "${after:-0}" -gt "${before:-0}" ] || { good=no; echo "      a session of node$k is unknown on the other node"; }
done
[ $good = yes ] && row OK "sessions are copied in both directions" || row OPEN "sessions are copied in both directions"
sed -n '/<Location "\/balancer-manager">/,/<\/Location>/p' /etc/httpd/conf.d/portal.conf | grep -qE 'Require (local|ip|host)' && row OK "the balancer's switches are closed to others" || row OPEN "the balancer's switches are closed to others"
rm -f "$jar"; echo "open points: $n"
