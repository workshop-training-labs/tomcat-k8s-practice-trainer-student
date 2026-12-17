#!/usr/bin/env bash
# Do the branch team's three containers work?
n=0; row() { printf '%-5s %s\n' "$1" "$2"; [ "$1" = OK ] || n=$((n+1)); }
running() { [ "$(podman inspect -f '{{.State.Status}}' "$1" 2>/dev/null)" = running ]; }
curl -sf -m 3 -o /dev/null http://localhost:8089/ && row OK "branch-web answers on port 8089" || row OPEN "branch-web answers on port 8089"
running report && podman logs report 2>&1 | grep -q 'report ready' && row OK "report is ready" || row OPEN "report is ready"
running batch && row OK "batch is running" || row OPEN "batch is running"
[ "$(podman inspect -f '{{.HostConfig.Memory}}' report 2>/dev/null)" -gt 0 ] 2>/dev/null && row OK "report still has a memory limit" || row OPEN "report still has a memory limit"
echo "open points: $n"
