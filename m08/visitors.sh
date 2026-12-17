#!/usr/bin/env bash
# visitors.sh: three visitors who keep their session and one stream of new ones, until a file named "stop" appears.
# Then it prints how many answers were good. A session is lost when the visit counter starts again.
cd "$(dirname "$0")" || exit 1
url=http://app1.lab.local:8008/portal/api/info; d=$(mktemp -d); rm -f stop
regular() {
  local last=0 code visits
  while [ ! -f stop ]; do
    code=$(curl -s -m 8 -b "$d/jar$1" -c "$d/jar$1" -o "$d/body$1" -w '%{http_code}' $url)
    if [ "$code" != 200 ]; then echo "error"; continue; fi
    visits=$(jq -r .visits "$d/body$1"); [ "$visits" -gt "$last" ] && echo "ok" || echo "lost"; last=$visits
  done
}
new() { while [ ! -f stop ]; do curl -sf -m 8 -o /dev/null $url && echo "ok" || echo "error"; done; }
for k in 1 2 3; do regular $k > "$d/out$k" & done; new > "$d/out4" & wait
c() { cat "$d"/out* | grep -c "^$1$"; }
echo "good answers: $(c ok), errors: $(c error), lost sessions: $(c lost)"
rm -rf "$d" stop
