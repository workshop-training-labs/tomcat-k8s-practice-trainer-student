#!/usr/bin/env bash
# Start of Module 14: the network 'bank' and the database password ready, no database yet.
. "$(dirname "$0")/../lib/setup-lib.sh"
servers_stopped
stack_gone
need_registry
need_app
need_work m14
mkdir -p "$WORK/m14/init"; cp "$WORK/app/portal/sql/schema.sql" "$WORK/m14/init/"
need_db_secret
podman network create bank >/dev/null; ok "network bank"
done_msg "Module 14"
