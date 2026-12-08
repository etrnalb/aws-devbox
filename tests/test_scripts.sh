#!/bin/bash
# Tests idle-shutdown.sh with fake commands, and the setup.sh estimate. Touches nothing real.
cd "$(dirname "$0")/.." || exit 1
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail=0

printf '#!/bin/sh\necho stopped > "%s/stopped"\n' "$tmp" > "$tmp/shutdown"
printf '#!/bin/sh\nexit ${SESSION:-1}\n' > "$tmp/pgrep"
chmod +x "$tmp/shutdown" "$tmp/pgrep"

case_() { # case_ <name> <minutes since active> <load> <session: 0 yes, 1 no> <expect: stop|stay>
  rm -f "$tmp/stopped"
  touch -d "$2 minutes ago" "$tmp/stamp"
  echo "0.00 $3 0.00 1/100 1" > "$tmp/load"
  PATH="$tmp:$PATH" SESSION=$4 STAMP="$tmp/stamp" LOADAVG="$tmp/load" bash idle-shutdown.sh 60
  got=stay
  [ -e "$tmp/stopped" ] && got=stop
  if [ "$got" = "$5" ]; then echo "ok   $1"; else echo "FAIL $1: $got"; fail=1; fi
}

case_ "idle long enough"        90 0.01 1 stop
case_ "idle, not long enough"   30 0.01 1 stay
case_ "open session"            90 0.01 0 stay
case_ "busy processor"          90 1.20 1 stay

# 100 h of t3a.large, 32 GB, snapshots: 7.52 + 0.50 + 2.56 + 1.60 = 12.18
out=$(printf '\n\n\n\n\n\n' | ./setup.sh --dry-run)
if grep -q 'total      \$   12.18' <<< "$out"; then echo "ok   cost estimate"; else echo "FAIL cost estimate"; echo "$out"; fail=1; fi
exit $fail
