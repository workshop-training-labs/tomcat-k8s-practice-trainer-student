#!/usr/bin/env bash
# Start of Module 7: Tomcat as installed, the database running, the portal opening a new connection for every page.
. "$(dirname "$0")/../lib/setup-lib.sh"
rm -f /opt/apps/portal.war
tomcat_reset
need_work m07
need_portal_war 1.0
need_db
tomcat_jdbc_driver
printf 'portal.db.password=%s\n' "$(db_password)" >> "$TOMCAT/conf/catalina.properties"
cp "$WORK/app/portal/target/portal.war" /opt/apps/portal.war
cp "$COURSE/m07/portal-1-direct.xml" "$TOMCAT/conf/Catalina/localhost/portal.xml"
sudo systemctl restart tomcat
for _ in $(seq 60); do curl -sf -o /dev/null http://localhost:8080/portal/health/ready && break; sleep 1; done
curl -sf http://localhost:8080/portal/health/ready >/dev/null || fail "the portal did not become ready: see /opt/tomcat/logs"
ok "portal at http://localhost:8080/portal/ with its database, without a pool"
done_msg "Module 7"
