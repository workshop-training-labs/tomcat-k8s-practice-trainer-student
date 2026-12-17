#!/usr/bin/env bash
# Is the monitoring of this Tomcat complete? Changes nothing.
MYIP=$(hostname -I | cut -d' ' -f1); n=0
row() { printf '%-5s %s\n' "$1" "$2"; [ "$1" = OK ] || n=$((n+1)); }
curl -sf -m 3 -o /dev/null http://localhost:8080/portal/health/live && row OK "the portal answers" || row OPEN "the portal answers"
v=$(curl -s -m 3 'http://localhost:9090/api/v1/query?query=up' | jq -r '.data.result[0].value[1]' 2>/dev/null)
[ "$v" = 1 ] && row OK "Prometheus reads Tomcat's numbers" || row OPEN "Prometheus reads Tomcat's numbers"
tail -n 1 "/opt/tomcat/logs/localhost_access_log.$(date +%F).txt" | grep -qE ' [0-9]+ http-nio' && row OK "the access log shows the time taken" || row OPEN "the access log shows the time taken"
if ! curl -sf -m 3 -o /dev/null http://localhost:8081/portal/health/live; then row OPEN "the operations port answers here"
elif curl -s -m 3 -o /dev/null "http://$MYIP:8081/"; then row OPEN "the operations port is closed to others"
else row OK "the operations port is closed to others"; fi
echo "open points: $n"
