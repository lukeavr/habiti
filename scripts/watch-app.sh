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
  if [ -n "$pid" ] && [ "$line" = "$last" ]; then
    waiting=$((waiting + 1))
  else
    waiting=0
  fi
  last=$line
  # Only while a test is running: between tests the last step says "Tear Down".
  if [[ "$line" == *"Tear Down"* ]]; then waiting=0; fi
  if [ "$waiting" -eq 4 ]; then
    echo "APP-SAMPLE $(ps -o %cpu= -p "$pid")% CPU, $line"
    sample "$pid" 2 -mayDie -file /tmp/sample.txt >/dev/null 2>&1
    sed '/^Binary Images/,$d' /tmp/sample.txt | head -c 90000
    # The first of the two readings has no processor use yet.
    top -l 2 -n 15 -o cpu -s 3 -stats pid,command,cpu,mem,state | tail -26
    echo "APP-SAMPLE-END"
  fi
done
