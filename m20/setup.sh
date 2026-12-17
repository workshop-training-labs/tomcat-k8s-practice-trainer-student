#!/usr/bin/env bash
# Start of Module 20: the portal of Module 19 in production, its database still without storage.
. "$(dirname "$0")/../lib/setup-lib.sh"
servers_stopped
stack_gone
need_registry
need_cluster
need_slim_images 1.0 1.1
in_cluster localhost:5001/portal/portal:1.0-slim localhost:5001/portal/portal:1.1-slim
kubectl delete namespace bank bank-dev --ignore-not-found --wait=false >/dev/null 2>&1
namespace_fresh bank-prod
need_app
need_bank_prod
need_work m20
done_msg "Module 20"
