#!/usr/bin/env bash
# What happened on Friday evening
cd "$(dirname "$0")/.." || exit 1
R=localhost:5001/branch/notice
t=$(mktemp -d); cp notice/Containerfile "$t/"; echo '<h1>TEST TEST TEST</h1>' > "$t/index.html"
podman build -q -t $R:1.0 "$t" > /dev/null && podman push -q $R:1.0
podman rmi -f $R:1.0 > /dev/null; rm -rf "$t"
podman rm -f -t 0 notice > /dev/null 2>&1
podman stop registry > /dev/null
sed -i 's/^IMAGE=.*/IMAGE=localhost:5001\/branch\/notices:1.0/' run-notice.sh
echo "done, have a nice weekend"
