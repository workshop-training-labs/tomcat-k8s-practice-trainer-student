#!/usr/bin/env bash
# Starts the branch notice from the registry
IMAGE=localhost:5001/branch/notice:1.0
podman rm -f -t 0 notice > /dev/null 2>&1
podman run -d --name notice --pull always -p 8088:80 "$IMAGE" > /dev/null || exit 1
until curl -sf http://localhost:8088/; do sleep 0.5; done
