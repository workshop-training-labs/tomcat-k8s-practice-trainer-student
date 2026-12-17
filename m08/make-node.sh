#!/usr/bin/env bash
# make-node.sh <1|2>: a CATALINA_BASE for one portal server: its own folder, ports and name, the same server.xml and WAR
set -euo pipefail
n=$1; other=$((3 - n)); cd "$(dirname "$0")"
rm -rf "node$n"; /opt/tomcat/bin/makebase.sh "node$n" > /dev/null
cp node.xml "node$n/conf/server.xml"; cp ../app/portal/target/portal.war "node$n/webapps/"
echo 'CATALINA_OPTS="-Xmx256m -DjvmRoute=node'"$n"'"' > "node$n/bin/setenv.sh"
cat >> "node$n/conf/catalina.properties" <<PROPS
# this node, and the other one
node.http=8${n}80
node.cluster=400$n
node.id={0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,$n}
peer.cluster=400$other
peer.id={0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,$other}
PROPS
echo "node$n: port 8${n}80, session copies on port 400$n"
