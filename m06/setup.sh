#!/usr/bin/env bash
# Start of Module 6: Tomcat as installed with the portal (no login), nothing monitored yet.
. "$(dirname "$0")/../lib/setup-lib.sh"
podman rm -f prometheus >/dev/null 2>&1 || true
rm -f /opt/apps/portal.war
tomcat_fresh
need_work m06
done_msg "Module 6"
