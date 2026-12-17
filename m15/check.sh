#!/usr/bin/env bash
# Does the whole stack answer through the web server?
n=0; row() { printf '%-5s %s\n' "$1" "$2"; [ "$1" = OK ] || n=$((n+1)); }
W=http://localhost:8088
s=$(podman inspect -f '{{.State.Status}}' bank_web_1 2>/dev/null)
[ "$s" = running ] && row OK "the web server runs" || row OPEN "the web server runs (now: ${s:-missing}; podman logs bank_web_1)"
for i in $(seq 30); do c=$(curl -s -o /dev/null -m 3 -w '%{http_code}' $W/portal/health/live); [ "$c" = 200 ] && break; [ "$s" = running ] || break; [ "$c" = 000 ] && [ "$i" -gt 6 ] && break; sleep 0.5; done
[ "$c" = 200 ] && row OK "the portal answers through the web server" || row OPEN "the portal answers through the web server (HTTP $c)"
for _ in $(seq 10); do r=$(curl -s -m 8 $W/portal/health/ready); [ "$r" = ready ] && break; [ "$c" = 200 ] || break; sleep 0.5; done
[ "$r" = ready ] && row OK "the portal reaches its database" || row OPEN "the portal reaches its database: $(echo "${r:-nothing}" | tr '\n' ' ' | cut -c1-110)"
echo "open points: $n"
