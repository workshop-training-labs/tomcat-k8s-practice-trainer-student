#!/usr/bin/env bash
# Start of Module 16: the files for two portal images, the database on the network 'bank', and Trivy's databases ready.
. "$(dirname "$0")/../lib/setup-lib.sh"
servers_stopped
stack_gone
need_registry
need_portal_image
need_work m16
need_bank_db
I="$WORK/m16/image"
[ -d "$I/maven" ] || cp -r "$(dirname "$(dirname "$(readlink -f "$(command -v mvn)")")")" "$I/maven"
[ -d "$I/m2" ] || cp -r "$HOME/.m2/repository" "$I/m2"
mkdir -p "$I/src"; cp -r "$COURSE/app/portal/pom.xml" "$COURSE/app/portal/src" "$I/src/"
cp "$DIST"/jdbc/postgresql-*.jar "$I/postgresql.jar"
cp "$COURSE/m12/portal/portal-pool.xml" "$COURSE/m12/portal/entrypoint.sh" "$I/"
ok "Maven, its library folder and the portal's source in ~/lab/work/m16/image"
need_trivy_db
done_msg "Module 16"
