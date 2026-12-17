#!/bin/sh
# With a database: switch the connection pool on. Then become Tomcat.
set -e
if [ -n "$PORTAL_DB_URL" ]; then
  cp /opt/portal/portal-pool.xml /opt/tomcat/conf/Catalina/localhost/portal.xml
  echo "portal: environment ${PORTAL_ENV}, database pool for ${PORTAL_DB_URL}"
else
  echo "portal: environment ${PORTAL_ENV}, no database: demo data"
fi
exec /opt/tomcat/bin/catalina.sh run
