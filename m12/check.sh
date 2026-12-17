#!/usr/bin/env bash
# Is the portal in production really connected?
n=0; row() { printf '%-5s %s\n' "$1" "$2"; [ "$1" = OK ] || n=$((n+1)); }
P=http://localhost:8091/portal
for _ in $(seq 40); do curl -sf -o /dev/null $P/health/live && break; sleep 0.5; done
curl -sf -o /dev/null $P/health/live && row OK "the portal runs" || row OPEN "the portal runs"
[ "$(curl -s $P/api/info | jq -r .environment 2>/dev/null)" = production ] && row OK "it knows that it is production" || row OPEN "it knows that it is production"
[ "$(curl -s $P/api/info | jq -r .database 2>/dev/null)" = pool ] && row OK "it uses the database, through a pool" || row OPEN "it uses the database, through a pool (now: $(curl -s $P/api/info | jq -r .database 2>/dev/null))"
r=$(curl -s -m 8 $P/health/ready); [ "$r" = ready ] && row OK "the database answers" || row OPEN "the database answers: $(echo "$r" | cut -c1-110)"
echo "open points: $n"
