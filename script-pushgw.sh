#!/bin/bash
PUSHGW="http://localhost:9091"
JOB="server_metrics"
INSTANCE=$(hostname)
CPU_LOAD=$(awk '{print $1}' /proc/loadavg)
MEM_USED=$(free | awk '/Mem:/ {print $3}')
DISK_USED=$(df / | awk 'NR==2 {gsub("%",""); print $5}')
TIMESTAMP=$(date +%s)
cat <<METRICS | curl --silent --data-binary @- ${PUSHGW}/metrics/job/${JOB}/instance/${INSTANCE}
system_load ${CPU_LOAD}
memory_used_kb ${MEM_USED}
disk_used_percent ${DISK_USED}
last_run_timestamp ${TIMESTAMP}
METRICS
