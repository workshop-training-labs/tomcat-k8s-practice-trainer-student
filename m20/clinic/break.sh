#!/usr/bin/env bash
# break.sh 1|2|3: breaks one thing and tells you what the customer says. Don't read it before you have found the fault.
k() { kubectl -n bank-prod "$@" > /dev/null 2>&1; }
case "${1:-}" in
  1) k scale statefulset db --replicas=0
     for _ in $(seq 40); do r=$(kubectl -n bank-prod get deployment portal -o jsonpath='{.status.readyReplicas}'); [ "${r:-0}" = 0 ] && break; sleep 1; done
     echo 'Larkfield service desk: "The portal says Service Temporarily Unavailable. All branches!"' ;;
  2) k set image deployment/portal portal=localhost:5001/portal/portal:1.2-slim
     echo 'Application developers: "We released half an hour ago. Why do customers still see the old version?"' ;;
  3) new=$(openssl rand -hex 12)
     k patch secret portal-db -p "{\"stringData\":{\"PORTAL_DB_PASSWORD\":\"$new\"}}"
     k rollout restart deployment/portal
     echo 'Information security: "We have changed the database password in the Secret, as every quarter. Is all well?"' ;;
  *) echo "usage: clinic/break.sh 1|2|3"; exit 1 ;;
esac
