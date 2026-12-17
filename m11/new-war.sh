#!/usr/bin/env bash
# new-war.sh <version>: what the developers do all day: build a new portal.war
set -e
( cd ~/lab/work/app/portal && mvn -o -q package -Drevision="$1" )
cp ~/lab/work/app/portal/target/portal.war "$(dirname "$0")/app/portal.war"
echo "new portal.war, version $1"
