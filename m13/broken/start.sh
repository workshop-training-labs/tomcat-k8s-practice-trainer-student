#!/usr/bin/env bash
# Starts the database and the portal after a restart of the server
podman rm -f -t 0 db portal > /dev/null 2>&1
podman network exists bank || podman network create bank > /dev/null
podman network exists front || podman network create front > /dev/null
podman run -d --name db --network bank -v ./init:/docker-entrypoint-initdb.d:ro,Z \
  -e POSTGRES_USER=portal -e POSTGRES_DB=portal --secret portal-db-password,type=env,target=POSTGRES_PASSWORD \
  docker.io/library/postgres:16
podman run -d --name portal --network front -p 8091:80 \
  -e PORTAL_DB_URL=jdbc:postgresql://10.89.99.7:5432/portal \
  --secret portal-db-password,type=env,target=PORTAL_DB_PASSWORD \
  localhost:5001/portal/portal:1.0
