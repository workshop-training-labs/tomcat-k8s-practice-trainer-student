#!/usr/bin/env bash
# Starts the portal as information security wants it
podman rm -f -t 2 portal > /dev/null 2>&1
podman run -d --name portal --network bank --memory 512m -p 8091:8080 \
  --read-only --tmpfs /opt/tomcat/temp --tmpfs /opt/tomcat/work \
  --privileged \
  -e PORTAL_ENV=production -e PORTAL_DB_URL=jdbc:postgresql://db:5432/portal \
  --secret portal-db-password,type=env,target=PORTAL_DB_PASSWORD \
  localhost:5001/portal/portal:single
