#!/usr/bin/env bash
# Start of Module 3: Tomcat as installed and running, the portal's source code in ~/lab/work/app, nothing deployed yet.
. "$(dirname "$0")/../lib/setup-lib.sh"
rm -f "$TOMCAT"/conf/Catalina/localhost/*.xml
tomcat_reset
need_work m03
need_app
done_msg "Module 3"
