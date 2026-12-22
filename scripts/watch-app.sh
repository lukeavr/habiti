#!/bin/bash
# watch-app.sh TEST_LOG
# Runs beside the tests. When a test waits a long time for an answer from the app, this prints what the
# app is doing, so the timeout can be explained from the log (spec 12.2).
log=$1
waiting=0
last=""
while sleep 5; do
  line=$(grep "^    t = " "$log" 2>/dev/null | tail -1)
  pid=$(pgrep -x Habiti | tail -1)
  if [ -n "$pid" ] && [ "$line" = "$last" ] && [[ "$line" == *"Checking existence"* || "$line" == *"Find the"* ]]; then
    waiting=$((waiting + 1))
  else
    waiting=0
  fi
  last=$line
  if [ "$waiting" -eq 3 ]; then
    echo "APP-SAMPLE $(ps -o %cpu= -p "$pid")% CPU, $line"
    sample "$pid" 2 -mayDie -file /tmp/sample.txt >/dev/null 2>&1
    head -c 90000 /tmp/sample.txt
    echo "APP-SAMPLE-END"
  fi
done
