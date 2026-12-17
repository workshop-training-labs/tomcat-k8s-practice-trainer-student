#!/usr/bin/env bash
# Three containers of the branch team, started "the same way as on the old server"
podman rm -f -t 0 branch-web report batch > /dev/null 2>&1
podman run -d --name branch-web -p 8089:8080 docker.io/library/nginx:stable
podman run -d --name report --memory 16m --memory-swap 16m docker.io/library/busybox \
  sh -c 'echo "collecting 40 MB of figures"; figures=$(head -c 40m /dev/zero | tr "\0" x); echo "report ready"; sleep 3600'
podman run -d --name batch docker.io/library/busybox \
  sh -c 'echo "batch starts"; slep 3600'
