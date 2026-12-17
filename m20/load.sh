#!/usr/bin/env bash
# load.sh <seconds>: month-end. Four customers let the portal calculate without a pause
end=$((SECONDS + ${1:-60}))
for _ in 1 2 3 4; do
  ( while [ $SECONDS -lt $end ]; do curl -s -o /dev/null -m 10 "http://portal.localhost:9080/portal/work?ms=500"; done ) &
done
wait
