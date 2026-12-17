#!/usr/bin/env bash
# Start of Module 2: Tomcat as installed and running, nothing of Module 1 left running.
. "$(dirname "$0")/../lib/setup-lib.sh"
systemctl --user disable --now tomcat-branch-a >/dev/null 2>&1 || true
rm -f "$TOMCAT/conf/Catalina/localhost/branch.xml"
tomcat_reset
need_work m02
done_msg "Module 2"
