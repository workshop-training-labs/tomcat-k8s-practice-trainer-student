#!/usr/bin/env bash
# Starts the bank's database
podman rm -f -t 5 db > /dev/null 2>&1
podman run -d --name db --network bank \
  -v ./init:/docker-entrypoint-initdb.d:ro \
  -v bank_data:/var/lib/postgres/data \
  -e POSTGRES_USER=portal -e POSTGRES_DB=portal \
  --secret portal-db-password,type=env,target=POSTGRES_PASSWORD \
  docker.io/library/postgres:16
