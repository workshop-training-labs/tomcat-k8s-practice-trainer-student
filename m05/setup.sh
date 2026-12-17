#!/usr/bin/env bash
# Start of Module 5: Tomcat as installed, the portal deployed without a login, the database running.
. "$(dirname "$0")/../lib/setup-lib.sh"
rm -f /opt/apps/portal.war
tomcat_fresh
need_work m05
need_db
done_msg "Module 5"
