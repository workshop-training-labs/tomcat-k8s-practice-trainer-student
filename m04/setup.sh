#!/usr/bin/env bash
# Start of Module 4: Tomcat as installed and running, portal.war built, no proxy running.
. "$(dirname "$0")/../lib/setup-lib.sh"
sudo systemctl stop nginx; sudo systemctl stop httpd
rm -f /etc/nginx/conf.d/portal.conf /etc/httpd/conf.d/portal.conf /etc/pki/tls/lab/portal.* "$TOMCAT"/conf/Catalina/localhost/*.xml
rm -rf /opt/apps/app1 /opt/apps/app2 2>/dev/null || true
tomcat_reset
need_work m04
need_portal_war 1.0
done_msg "Module 4"
