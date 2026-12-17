#!/usr/bin/env bash
# The go-live check: is the portal ready for Friday 16:00?
n=0; t=0; row() { t=$((t+1)); if [ "$1" = 0 ]; then printf 'OK    %s\n' "$2"; else printf 'OPEN  %s\n' "$2"; n=$((n+1)); fi; }
k() { kubectl -n bank-prod "$@" 2>/dev/null; }
for _ in $(seq "${WAIT:-20}"); do c=$(curl -s -o /dev/null -m 5 -w '%{http_code}' http://portal.localhost:9080/portal/health/ready); [ "$c" = 200 ] && break; sleep 1; done
for _ in $(seq "${WAIT:-20}"); do d=$(k get deploy portal -o json | jq -r '.status | "\(.updatedReplicas) \(.readyReplicas) \(.replicas)"'); read -r u r a <<< "$d"; [ "$u" = "$a" ] && [ "$r" = "$a" ] && [ "${r/null/0}" -ge 2 ] && break; sleep 1; done
[ "$c" = 200 ]; row $? "customers reach the portal, and the portal its database (HTTP $c)"
[ "$u" = "$a" ] && [ "$r" = "$a" ] && [ "${r/null/0}" -ge 2 ]; row $? "every portal has the current version and is ready (new: $u, ready: $r, all: $a)"
k get deploy portal -o json | jq -e '.spec.template.spec.containers[0] | .securityContext.readOnlyRootFilesystem and .livenessProbe and .readinessProbe and .resources.limits.memory' > /dev/null; row $? "read-only, with probes and a memory limit"
[ "$(k get pvc data-db-0 -o jsonpath='{.status.phase}')" = Bound ]; row $? "the database has a disk of its own"
[ "$(k exec db-0 -- psql -U portal -tAc 'SELECT count(*) FROM accounts')" = 3 ]; row $? "the bank's accounts are there"
k get hpa portal > /dev/null; row $? "it grows at month-end"
k get deploy,sts -o yaml | grep -qE 'PASSWORD$' && ! k get deploy,sts -o yaml | grep -q "$(k get secret portal-db -o jsonpath='{.data.PORTAL_DB_PASSWORD}' | base64 -d)"; row $? "no password in the YAML"
echo "open points: $n of $t"
