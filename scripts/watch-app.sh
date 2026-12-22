#!/bin/bash
# Runs beside the tests. When the app in the simulator stays busy, or does nothing at all, for a while,
# this prints what it is doing, so a test that timed out can be explained from the log (spec 12.2).
busy=0
idle=0
last=""
while sleep 6; do
  pid=$(pgrep -x Habiti | tail -1)
  [ -n "$pid" ] || continue
  if [ "$pid" != "$last" ]; then busy=0; idle=0; last=$pid; fi
  cpu=$(ps -o %cpu= -p "$pid" | cut -d. -f1 | tr -d ' ')
  if [ "${cpu:-0}" -ge 90 ]; then busy=$((busy + 1)); else busy=0; fi
  if [ "${cpu:-0}" -le 1 ]; then idle=$((idle + 1)); else idle=0; fi
  if [ "$busy" -eq 5 ] || [ "$idle" -eq 7 ]; then
    echo "APP-SAMPLE (${cpu}% CPU)"
    sample "$pid" 2 -mayDie -file /tmp/sample.txt >/dev/null 2>&1
    head -c 60000 /tmp/sample.txt
    echo "APP-SAMPLE-END"
  fi
done
