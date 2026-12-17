#!/usr/bin/env bash
# Start of Module 18: the cluster, both versions of the portal image (1.0 already in the cluster), an empty namespace 'bank'.
. "$(dirname "$0")/../lib/setup-lib.sh"
servers_stopped
stack_gone
need_registry
need_cluster
need_slim_images 1.0 1.1
in_cluster localhost:5001/portal/portal:1.0-slim
not_in_cluster localhost:5001/portal/portal:1.1-slim
namespace_fresh bank
need_work m18
done_msg "Module 18"
