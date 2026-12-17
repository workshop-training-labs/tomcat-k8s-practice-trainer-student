#!/usr/bin/env bash
# Starts the portal in production
podman rm -f -t 0 portal-prod > /dev/null 2>&1
podman run -d --name portal-prod --memory 512m -p 8091:8080 \
  -e PORTAL_ENV=production \
  -e PORTAL_DB_URI=jdbc:postgresql://localhost:5432/portal \
  --secret portal-db-password,type=env,target=PORTAL_DB_PASS \
  localhost:5001/portal/portal:1.0
