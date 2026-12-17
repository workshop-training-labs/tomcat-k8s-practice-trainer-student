#!/usr/bin/env bash
# try.sh: builds app/Containerfile, runs it, and says what works
cd "$(dirname "$0")/app" || exit 1
n=0; row() { printf '%-5s %s\n' "$1" "$2"; [ "$1" = OK ] || n=$((n+1)); }
podman rm -f -t 0 try > /dev/null 2>&1
if podman build -t localhost/portal-try . > ../try.log 2>&1; then row OK "the image builds"
else row OPEN "the image builds"; tail -n 2 ../try.log | cut -c1-200; echo "open points: at least 1"; exit 1; fi
podman run -d --name try -p 8090:8080 localhost/portal-try > /dev/null
for _ in $(seq 30); do curl -sf -o /dev/null http://localhost:8090/portal/health/live && break
  [ "$(podman inspect -f '{{.State.Status}}' try)" = running ] || break; sleep 0.5; done
curl -sf -o /dev/null http://localhost:8090/portal/health/live && row OK "the portal answers on port 8090" || row OPEN "the portal answers on port 8090"
u=$(podman run --rm localhost/portal-try id -u); [ "$u" != 0 ] && row OK "it doesn't run as root (user $u)" || row OPEN "it doesn't run as root (user $u)"
podman run --rm localhost/portal-try ls / | grep -q '^build$' && row OPEN "no project folder in the image" || row OK "no project folder in the image"
podman rm -f -t 2 try > /dev/null 2>&1
echo "open points: $n"
