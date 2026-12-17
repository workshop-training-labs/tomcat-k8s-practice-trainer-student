#!/usr/bin/env bash
# ask.sh <seconds>: a customer inside the cluster asks the portal again and again; which versions answered, how many errors?
kubectl exec ask -- sh -c '
  end=$(( $(date +%s) + '"${1:-20}"' ))
  while [ $(date +%s) -lt $end ]; do
    wget -q -T 2 -O- http://portal/portal/api/info 2>/dev/null | sed "s/.*\"version\":\"\([^\"]*\)\".*/version \1/" | grep . || echo "error"
    sleep 0.05
  done' < /dev/null | sort | uniq -c
