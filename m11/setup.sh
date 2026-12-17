#!/usr/bin/env bash
# Start of Module 11: the portal's WAR built, the registry running, none of this module's images left.
. "$(dirname "$0")/../lib/setup-lib.sh"
servers_stopped
containers_gone slow good hand try
old=$(podman images --format '{{.Repository}}:{{.Tag}}' | grep -E '^localhost/portal-(slow|good|hand|try)' || true)
[ -z "$old" ] || podman rmi -f $old >/dev/null   # unquoted on purpose: one name per word
podman image prune -f >/dev/null
need_registry
need_work m11
need_portal_war 1.0
cp "$DIST"/apache-tomcat-11.*.tar.gz "$WORK/m11/app/apache-tomcat.tar.gz"
cp "$WORK/app/portal/target/portal.war" "$WORK/m11/app/portal.war"
ok "Tomcat and portal.war 1.0 in ~/lab/work/m11/app"
done_msg "Module 11"
