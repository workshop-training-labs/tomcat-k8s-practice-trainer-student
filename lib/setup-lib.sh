# shellcheck shell=bash
# setup-lib.sh - shared steps for the module catch-up scripts (mNN/setup.sh), run by 'lab start mNN'.
# Each mNN/setup.sh sources this file and lists what its module starts from, for example:
#
#   . "$(dirname "$0")/../lib/setup-lib.sh"
#   need_work m05            # your copy of the module files in ~/lab/work/m05
#   need_portal_war          # ~/lab/work/app/portal/target/portal.war built
#   tomcat_fresh             # /opt/tomcat/conf as installed, the portal deployed, Tomcat running
#   need_db                  # PostgreSQL 16 container 'portal-db' with the portal's tables
#   done_msg
#
# Rules: safe to run more than once; never deletes your work (anything replaced is saved under
# ~/lab/work/saved/<time>/ first); no downloads (everything is on the VM); plain-words output.
set -euo pipefail

COURSE="${COURSE:-$HOME/lab/course}"
WORK="$HOME/lab/work"
TOMCAT=/opt/tomcat
DIST=/opt/dist
STAMP=$(date +%Y%m%d-%H%M%S)
SAVED="$WORK/saved/$STAMP"
DB_ENV="$HOME/.config/lab/portal-db.env"   # the lab database password (made on first use, only on this VM)

say()  { printf '  %s\n' "$*"; }
ok()   { printf '  OK    %s\n' "$*"; }
fail() { printf '  FAIL  %s\n' "$*" >&2; exit 1; }

save_copy() {   # save_copy <path>: keep a copy of something before it is replaced
  [ -e "$1" ] || return 0
  mkdir -p "$SAVED"
  cp -a "$1" "$SAVED/" && say "saved your $(basename "$1") in ${SAVED/#$HOME/~}/"
}

need_work() {   # need_work mNN: copy the module's files to ~/lab/work/mNN (only files you don't have yet)
  local m=$1
  [ -d "$COURSE/$m" ] || fail "no $m in ~/lab/course: run 'lab update'"
  mkdir -p "$WORK/$m"
  cp -rn "$COURSE/$m/." "$WORK/$m/"
  ok "module files in ~/lab/work/$m"
}

need_app() {    # your copy of the course app in ~/lab/work/app (only files you don't have yet)
  mkdir -p "$WORK/app"
  cp -rn "$COURSE/app/." "$WORK/app/"
  ok "course app in ~/lab/work/app"
}

need_portal_war() {   # need_portal_war [version]: build ~/lab/work/app/portal/target/portal.war if it isn't there
  local v=${1:-1.0} war="$WORK/app/portal/target/portal.war"
  need_app
  if [ -f "$war" ] && unzip -p "$war" WEB-INF/classes/portal.properties 2>/dev/null | grep -qx "version=$v"; then
    ok "portal.war $v already built"; return 0
  fi
  ( cd "$WORK/app/portal" && mvn -o -q package -Drevision="$v" ) >/dev/null || fail "the portal did not build: run 'mvn -o package' in ~/lab/work/app/portal to see why"
  ok "portal.war $v built (Maven, offline)"
}

tomcat_wait() {   # wait until Tomcat answers on port 8080
  for _ in $(seq 60); do curl -s -o /dev/null http://localhost:8080/ && return 0; sleep 1; done
  fail "Tomcat did not answer on port 8080 within 60 s: see 'sudo journalctl -u tomcat -n 50'"
}

tomcat_reset() {  # /opt/tomcat/conf, setenv.sh and webapps back as installed, Tomcat running
  local tgz
  tgz=$(ls "$DIST"/apache-tomcat-11.*.tar.gz 2>/dev/null | head -1)
  [ -n "$tgz" ] || fail "the Tomcat tarball is missing from $DIST"
  sudo systemctl stop tomcat
  save_copy "$TOMCAT/conf"
  save_copy "$TOMCAT/bin/setenv.sh"
  local tmp; tmp=$(mktemp -d)
  tar -xzf "$tgz" -C "$tmp" --strip-components=1
  # files are rewritten in place: the folders keep their owner and group rights
  find "$TOMCAT/conf" -type f -delete 2>/dev/null || fail "could not clear /opt/tomcat/conf (your copy is saved): ask your instructor"
  cp -r --no-preserve=mode "$tmp/conf/." "$TOMCAT/conf/"
  printf '# setenv.sh: JVM options for this Tomcat, read by catalina.sh at every start\n' > "$TOMCAT/bin/setenv.sh"
  find "$TOMCAT/webapps" -mindepth 1 -delete 2>/dev/null || fail "could not clear /opt/tomcat/webapps: ask your instructor"
  cp -r --no-preserve=mode "$tmp/webapps/." "$TOMCAT/webapps/"
  rm -rf "$tmp"
  ok "Tomcat configuration and webapps as installed (your old configuration is saved)"
  sudo systemctl start tomcat
  tomcat_wait
  ok "Tomcat running at http://localhost:8080/"
}

tomcat_fresh() {  # tomcat_reset, plus the portal deployed as /portal
  tomcat_reset
  tomcat_deploy_portal
  for _ in $(seq 60); do curl -sf -o /dev/null http://localhost:8080/portal/health/live && break; sleep 1; done
  curl -sf -o /dev/null http://localhost:8080/portal/health/live || fail "the portal did not start: see /opt/tomcat/logs"
  ok "portal at http://localhost:8080/portal/"
}

tomcat_deploy_portal() {   # copy the built WAR to /opt/tomcat/webapps/portal.war
  need_portal_war "${1:-1.0}"
  cp "$WORK/app/portal/target/portal.war" "$TOMCAT/webapps/portal.war"
  ok "portal.war deployed"
}

tomcat_jdbc_driver() {   # the PostgreSQL JDBC driver in Tomcat's lib/ (M05 onwards)
  local jar
  jar=$(ls "$DIST"/jdbc/postgresql-*.jar 2>/dev/null | head -1)
  [ -n "$jar" ] || fail "the PostgreSQL JDBC driver is missing from $DIST/jdbc"
  cp -n "$jar" "$TOMCAT/lib/"
  ok "JDBC driver $(basename "$jar") in /opt/tomcat/lib"
}

db_password() {   # the lab database password: made once per VM, kept in ~/.config/lab (mode 600)
  if [ ! -s "$DB_ENV" ]; then
    mkdir -p "$(dirname "$DB_ENV")"; ( umask 077; printf 'PORTAL_DB_PASSWORD=%s\n' "$(openssl rand -hex 12)" > "$DB_ENV" )
  fi
  sed -n 's/^PORTAL_DB_PASSWORD=//p' "$DB_ENV"
}

need_db() {   # PostgreSQL 16 container 'portal-db' on localhost:5432, volume portal-data, the portal's tables loaded
  local pw; pw=$(db_password)
  if ! podman container exists portal-db; then
    podman run -d --name portal-db -p 127.0.0.1:5432:5432 -v portal-data:/var/lib/postgresql/data \
      -e POSTGRES_USER=portal -e POSTGRES_DB=portal -e POSTGRES_PASSWORD="$pw" docker.io/library/postgres:16 >/dev/null
  else
    podman start portal-db >/dev/null
  fi
  for _ in $(seq 60); do podman exec portal-db pg_isready -q -U portal -d portal 2>/dev/null && break; sleep 1; done
  podman exec portal-db pg_isready -q -U portal -d portal || fail "PostgreSQL did not start: see 'podman logs portal-db'"
  if ! podman exec portal-db psql -tAq -U portal -d portal -c 'SELECT 1 FROM accounts LIMIT 1' >/dev/null 2>&1; then
    need_app
    podman exec -i portal-db psql -q -U portal -d portal < "$WORK/app/portal/sql/schema.sql" >/dev/null 2>&1 \
      || fail "could not load the portal's tables"
  fi
  ok "database portal-db running (localhost:5432, user portal, password in ~/.config/lab/portal-db.env)"
}

need_cluster() {   # the kind cluster 'lab' (Day 5 only: Days 1-4 don't need it and save the memory)
  if kind get clusters 2>/dev/null | grep -qx lab; then ok "kind cluster lab"; return 0; fi
  say "no kind cluster yet: creating it (about 2 minutes)"
  lab cluster || fail "the kind cluster could not be created: run 'lab cluster' to see why"
}

containers_gone() {   # containers_gone <name>...: remove containers left over from an earlier try (never portal-db)
  local c
  for c in "$@"; do podman container exists "$c" && { podman rm -f -t 0 "$c" >/dev/null; say "removed the old container $c"; }; done
  return 0
}

servers_stopped() {   # the Tomcat service and the proxies of Days 1-2 stopped: the containers need their ports
  systemctl --user stop 'tomcat@*' 2>/dev/null || true
  sudo systemctl stop tomcat; sudo systemctl stop httpd; sudo systemctl stop nginx
  ok "the servers of Days 1 and 2 are stopped"
}

need_registry() {   # the private registry on localhost:5001 (volume registry-data), and Podman told that it has no HTTPS
  mkdir -p "$HOME/.config/containers/registries.conf.d"
  printf '[[registry]]\nlocation = "localhost:5001"\ninsecure = true\n' > "$HOME/.config/containers/registries.conf.d/lab.conf"
  podman container exists registry && podman start registry >/dev/null \
    || podman run -d --name registry -p 127.0.0.1:5001:5000 -v registry-data:/var/lib/registry docker.io/library/registry:2 >/dev/null
  for _ in $(seq 60); do curl -sf -o /dev/null http://localhost:5001/v2/ && break; sleep 0.5; done
  curl -sf -o /dev/null http://localhost:5001/v2/ || fail "the registry did not start: see 'podman logs registry'"
  ok "private registry on localhost:5001"
}

done_msg() { printf '  Done: you are at the start of %s.\n' "${1:-this module}"; }
