#!/usr/bin/env bash
# Does production answer at its own address?
n=0; row() { printf '%-5s %s\n' "$1" "$2"; [ "$1" = OK ] || n=$((n+1)); }
k() { kubectl -n bank-prod "$@"; }
sleep 2
for _ in $(seq 60); do r=$(k get deploy portal -o jsonpath='{.status.updatedReplicas}/{.status.readyReplicas}/{.status.replicas}' 2>/dev/null); [ "$r" = 2/2/2 ] && break; k get pods -l app=portal --sort-by=.metadata.creationTimestamp --no-headers 2>/dev/null | tail -n 1 | grep -q CreateContainerConfigError && break; sleep 1; done
[ "$r" = 2/2/2 ] && row OK "two portals are ready" || row OPEN "two portals are ready ($(k get pods -l app=portal --no-headers 2>/dev/null | awk '$3!="Terminating"{print $3}' | sort | uniq -c | xargs))"
for _ in $(seq 30); do k get pods -l app=portal --no-headers 2>/dev/null | grep -q Terminating || break; sleep 1; done   # let the old ones go first
sleep 2
e=$(k get endpointslices -l kubernetes.io/service-name=portal -o json | jq '[.items[].endpoints[]?]|length')
[ "${e:-0}" -ge 2 ] && row OK "the service finds them" || row OPEN "the service finds them (now: ${e:-0} addresses)"
for _ in $(seq 10); do c=$(curl -s -o /dev/null -m 5 -w '%{http_code}' http://portal.localhost:9080/portal/health/ready); [ "$c" = 200 ] && break; sleep 1; done
[ "$c" = 200 ] && row OK "http://portal.localhost:9080/portal/ answers" || row OPEN "http://portal.localhost:9080/portal/ answers (HTTP $c)"
echo "open points: $n"
