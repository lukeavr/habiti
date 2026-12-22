#!/bin/bash
# wait-until-quiet.sh [MAX_SECONDS]
# A simulator that has just started does a lot of work in the background, and on GitHub's small Macs
# that can leave the app without processor time for minutes, so tests time out. This waits until the
# Mac has calmed down, and then prints what is still busy (spec 12.2). It never fails the build.
max=${1:-420}
start=$SECONDS
while [ $((SECONDS - start)) -lt "$max" ]; do
  idle=$(top -l 2 -n 0 -s 5 | awk '/^CPU usage/ { idle = $7 } END { print int(idle) }')
  echo "After $((SECONDS - start)) s: ${idle}% idle, load $(sysctl -n vm.loadavg)"
  if [ "${idle:-0}" -ge 40 ]; then break; fi
  sleep 10
done
top -l 2 -n 15 -o cpu -s 3 -stats pid,command,cpu,mem | tail -16
