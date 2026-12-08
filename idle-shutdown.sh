#!/bin/bash
# Stop the machine once it has been idle for $1 minutes. Run every 5 minutes.
# Busy means an open Session Manager session, or a 5-minute load of 0.5 or more.
minutes=$1
stamp=${STAMP:-/run/devbox-last-active}   # /run is emptied on every boot
loadavg=${LOADAVG:-/proc/loadavg}

busy() {
  pgrep -f '[s]sm-session-worker' >/dev/null && return 0
  awk '{ exit !($2 >= 0.5) }' "$loadavg"
}

if busy || [ ! -e "$stamp" ]; then
  touch "$stamp"
elif [ $(( $(date +%s) - $(stat -c %Y "$stamp") )) -ge $(( minutes * 60 )) ]; then
  shutdown -h now
fi
