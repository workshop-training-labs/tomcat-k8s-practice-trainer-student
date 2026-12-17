#!/usr/bin/env bash
# Does the bank's database run with the bank's data?
n=0; row() { printf '%-5s %s\n' "$1" "$2"; [ "$1" = OK ] || n=$((n+1)); }
for _ in $(seq 60); do podman exec db pg_isready -q -h 127.0.0.1 -U portal 2>/dev/null && break; [ "$(podman inspect -f '{{.State.Status}}' db 2>/dev/null)" = running ] || break; sleep 0.5; done
podman exec db pg_isready -q -h 127.0.0.1 -U portal 2>/dev/null && row OK "the database runs" || row OPEN "the database runs (podman logs db: $(podman logs db 2>&1 | tail -n 1 | cut -c1-90))"
v=$(podman inspect db | jq -r '.[0].Mounts[] | select(.Destination=="/var/lib/postgresql/data") | .Name' | cut -c1-12)
[ "$v" = bank-data ] && row OK "its data folder is on the volume bank-data" || row OPEN "its data folder is on the volume bank-data (now: ${v:-none})"
[ "$(podman exec db psql -U portal -tAc 'SELECT note FROM proof' 2>/dev/null | head -n 1)" = kept ] && row OK "the bank's data is there" || row OPEN "the bank's data is there"
echo "open points: $n"
