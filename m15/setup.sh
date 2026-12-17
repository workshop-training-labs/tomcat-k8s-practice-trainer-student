#!/usr/bin/env bash
# Start of Module 15: the portal image and the files of the stack ready, nothing running.
. "$(dirname "$0")/../lib/setup-lib.sh"
servers_stopped
stack_gone
need_registry
need_portal_image
need_app
need_work m15
mkdir -p "$WORK/m15/init"; cp "$WORK/app/portal/sql/schema.sql" "$WORK/m15/init/"
need_db_secret
done_msg "Module 15"
