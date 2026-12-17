#!/usr/bin/env bash
# Is the portal in production hardened, and does it still work?
n=0; row() { printf '%-5s %s\n' "$1" "$2"; [ "$1" = OK ] || n=$((n+1)); }
P=http://localhost:8091/portal
for _ in $(seq 40); do r=$(curl -s -m 8 $P/health/ready); [ "$r" = ready ] && break; [ "$(podman inspect -f '{{.State.Status}}' portal)" = running ] || break; sleep 0.5; done
[ "$r" = ready ] && row OK "the portal works with its database" || row OPEN "the portal works with its database (podman logs portal: $(podman logs portal 2>&1 | tail -n 1 | cut -c1-110))"
i=$(podman inspect portal | jq -r '.[0].ImageName')
h=$(trivy image --quiet --skip-db-update --skip-java-db-update --offline-scan --scanners vuln --severity HIGH,CRITICAL --format json "$i" | jq '[.Results[]?.Vulnerabilities[]?]|length')
[ "$h" = 0 ] && row OK "its image has no high or critical vulnerability" || row OPEN "its image has no high or critical vulnerability (now: $h)"
podman inspect portal | jq -e '.[0].HostConfig | (.Privileged|not) and .ReadonlyRootfs' > /dev/null && [ "$(podman inspect portal | jq '.[0].EffectiveCaps|length')" = 0 ] \
  && row OK "read-only, not privileged, no capabilities" || row OPEN "read-only, not privileged, no capabilities"
echo "open points: $n"
