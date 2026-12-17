#!/usr/bin/env bash
# Start of Module 10: no registry yet, none of this module's images left.
. "$(dirname "$0")/../lib/setup-lib.sh"
servers_stopped
containers_gone registry notice
podman volume rm -f registry-data >/dev/null 2>&1 || true
rm -f "$HOME/.config/containers/registries.conf.d/lab.conf"
old=$(podman images --format '{{.Repository}}:{{.Tag}}' | grep -E '^localhost(:5001)?/(branch|release)/' || true)
[ -z "$old" ] || podman rmi -f $old >/dev/null   # unquoted on purpose: one name per word
podman image prune -f >/dev/null
podman image exists docker.io/library/registry:2 || fail "the image registry:2 is missing: ask your instructor"
need_work m10
done_msg "Module 10"
