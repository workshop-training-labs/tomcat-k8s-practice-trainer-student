#!/usr/bin/env bash
# Start of Module 19: the cluster with the portal image, and two empty namespaces, bank-dev and bank-prod.
. "$(dirname "$0")/../lib/setup-lib.sh"
servers_stopped
stack_gone
need_registry
need_cluster
need_slim_images 1.0 1.1
in_cluster localhost:5001/portal/portal:1.0-slim localhost:5001/portal/portal:1.1-slim
kubectl delete namespace bank --ignore-not-found --wait=false >/dev/null 2>&1
namespace_fresh bank-dev bank-prod
need_app
need_work m19
db_password >/dev/null; ok "database password in ~/.config/lab/portal-db.env"
done_msg "Module 19"
