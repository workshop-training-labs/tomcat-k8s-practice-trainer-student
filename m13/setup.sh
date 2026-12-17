#!/usr/bin/env bash
# Start of Module 13: the portal image and the database password ready, no network of the bank yet.
. "$(dirname "$0")/../lib/setup-lib.sh"
servers_stopped
stack_gone
need_registry
need_portal_image
need_app
need_work m13
mkdir -p "$WORK/m13/init"; cp "$WORK/app/portal/sql/schema.sql" "$WORK/m13/init/"
need_db_secret
done_msg "Module 13"
