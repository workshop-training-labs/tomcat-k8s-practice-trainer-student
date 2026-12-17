#!/usr/bin/env bash
# Start of Module 12: portal.war 1.0, the registry and the bank's database ready, none of this module's containers left.
. "$(dirname "$0")/../lib/setup-lib.sh"
servers_stopped
containers_gone portal-dev portal-prod quotes
podman secret exists portal-db-password && podman secret rm portal-db-password >/dev/null
old=$(podman images --format '{{.Repository}}:{{.Tag}}' | grep -E '^localhost:5001/(base|portal|insurer)/' || true)
[ -z "$old" ] || podman rmi -f $old >/dev/null   # unquoted on purpose: one name per word
need_registry
need_work m12
need_portal_war 1.0
need_db
cp "$DIST"/apache-tomcat-11.*.tar.gz "$WORK/m12/base/apache-tomcat.tar.gz"
cp "$DIST"/jdbc/postgresql-*.jar "$WORK/m12/portal/postgresql.jar"
cp "$WORK/app/portal/target/portal.war" "$WORK/m12/portal/portal.war"
ok "Tomcat, the JDBC driver and portal.war 1.0 in ~/lab/work/m12"
done_msg "Module 12"
