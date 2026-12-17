#!/usr/bin/env bash
# traffic.sh <1|2> [out|in]: take a node out of the balancer (it finishes what it has), or put it back.
# Without out or in, it only shows the state.
n=$1; port=8${n}80; url=http://app1.lab.local:8008/balancer-manager
case $2 in out) v=1 ;; in) v=0 ;; "") v= ;; *) echo "usage: traffic.sh <1|2> [out|in]"; exit 1 ;; esac
nonce=$(curl -s "$url" | grep -o 'nonce=[0-9a-f-]*' | head -n 1 | cut -d= -f2)
[ -n "$nonce" ] || { echo "the balancer's status page doesn't answer"; exit 1; }
[ -z "$v" ] || curl -s -o /dev/null -e "$url" -d "b=portal&w=http://127.0.0.1:$port&nonce=$nonce&w_status_S=$v" "$url"
now=$(curl -s "$url" | grep "127.0.0.1:$port" | grep -oE 'Init[^<]*' | head -n 1)
echo "node$n: $now"
