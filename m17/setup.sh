#!/usr/bin/env bash
# Start of Module 17: nothing of Days 1 to 4 running, so that the cluster has the memory.
. "$(dirname "$0")/../lib/setup-lib.sh"
servers_stopped
stack_gone
need_work m17
if kind get clusters 2>/dev/null | grep -qx lab; then namespace_fresh play; kubectl config set-context --current --namespace=default >/dev/null
else say "no cluster yet: you create it in Exercise 1 with 'lab cluster'"; fi
done_msg "Module 17"
