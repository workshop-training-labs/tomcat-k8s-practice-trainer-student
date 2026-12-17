#!/usr/bin/env bash
# Start of Module 8: the server's own Tomcat stopped (two new ones take over), no balancer running, portal.war built.
. "$(dirname "$0")/../lib/setup-lib.sh"
systemctl --user stop 'tomcat@*' 2>/dev/null || true
sudo systemctl stop httpd; sudo systemctl stop nginx
rm -f /etc/httpd/conf.d/portal.conf
tomcat_reset
sudo systemctl stop tomcat
need_work m08
need_portal_war 1.0
done_msg "Module 8"
