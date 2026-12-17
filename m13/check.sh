#!/usr/bin/env bash
# Does the portal find its database, also after the next restart?
n=0; row() { printf '%-5s %s\n' "$1" "$2"; [ "$1" = OK ] || n=$((n+1)); }
P=http://localhost:8091/portal
for _ in $(seq 20); do curl -sf -o /dev/null -m 2 $P/health/live && break; sleep 0.5; done
curl -sf -o /dev/null -m 2 $P/health/live && row OK "the portal answers on port 8091" || row OPEN "the portal answers on port 8091"
podman inspect portal | jq -r '.[0].Config.Env[]' | grep -q '^PORTAL_DB_URL=.*//db:' && row OK "it looks for the database by name" || row OPEN "it looks for the database by name"
for _ in $(seq 20); do r=$(curl -s -m 8 $P/health/ready); [ "$r" = ready ] && break; case "$r" in *starting*|*refused*) sleep 1;; *) break;; esac; done
[ "$r" = ready ] && row OK "the database answers" || row OPEN "the database answers: $(echo "${r:-nothing}" | cut -c1-120)"
echo "open points: $n"
