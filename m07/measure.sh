#!/usr/bin/env bash
# measure.sh <users> [seconds]: visitors open the account page without a pause; prints JMeter's summary and how many
# database connections (PostgreSQL calls them sessions) were opened meanwhile.
users=${1:-40}; seconds=${2:-15}; cd "$(dirname "$0")" || exit 1
sessions() { podman exec portal-db psql -U portal -d portal -tAc "select sessions from pg_stat_database where datname='portal'"; }
rm -f result.jtl; before=$(sessions)
jmeter -n -t portal.jmx -Jusers="$users" -Jseconds="$seconds" -l result.jtl -j jmeter.log | grep 'summary =' | tail -n 1
sleep 2   # PostgreSQL publishes its counters about once a second
echo "database connections opened: $(( $(sessions) - before - 1 ))"   # -1: our own look at the counter
