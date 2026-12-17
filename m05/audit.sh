#!/usr/bin/env bash
# Seven questions an auditor asks about this Tomcat. Changes nothing; run it before and after.
MYIP=$(hostname -I | cut -d' ' -f1); H=http://localhost:8080; n=0
row() { printf '%-5s %-46s %s\n' "$1" "$2" "$3"; [ "$1" = OK ] || n=$((n+1)); }
code() { curl -s -m 5 -o /dev/null -w '%{http_code}' "$@"; }

c=$(curl -s -m 5 "$H/portal/account"); case $c in *j_security_check*) row OK "account page asks for a login" "";; *) row OPEN "account page asks for a login" "anyone can read it";; esac
c=$(code "$H/examples/"); [ "$c" = 404 ] && row OK "example applications removed" "" || row OPEN "example applications removed" "/examples/ answers $c"
c=$(code "http://$MYIP:8080/manager/html"); a=$(sed -n 's/.*RemoteCIDRValve.*allow="\([^"]*\)".*/\1/p' /opt/tomcat/conf/Catalina/localhost/manager.xml 2>/dev/null)
case $c in
  403|404) row OK "Manager limited by address" "refused from $MYIP" ;;
  401) if [ -n "$a" ] && [[ $a != *0.0.0.0/0* ]]; then row OK "Manager limited by address" "$a"; else row OPEN "Manager limited by address" "no address rule"; fi ;;
  *) row OPEN "Manager limited by address" "answers $c from $MYIP" ;;
esac
if curl -s -m 5 "$H/nothing-here" | grep -q 'Apache Tomcat/'; then row OPEN "version number hidden" "shown on error pages"; else row OK "version number hidden" ""; fi
if (exec 3<>/dev/tcp/127.0.0.1/8005) 2>/dev/null; then row OPEN "shutdown port closed" "8005 is open"; else row OK "shutdown port closed" ""; fi
h=$(curl -sI -m 5 "$H/portal/"); grep -qi '^X-Frame-Options: DENY' <<<"$h" && row OK "browser protection headers" "" || row OPEN "browser protection headers" "no X-Frame-Options"
c=$(code -X POST -d 'name=x&message=y' "$H/portal/contact"); [ "$c" = 403 ] && row OK "forms from other sites refused" "" || row OPEN "forms from other sites refused" "POST answers $c"
echo "open points: $n"
