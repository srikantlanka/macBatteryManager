#!/bin/bash
# Dev helper: watch a BatteryManager drain; prints on every 5% step, on problems, and when the drain ends.
ST="$HOME/Library/Application Support/BatteryManager/state"; last_b=""; last_t=$(date +%s)
while true; do
  now=$(date +%s); [ $((now-last_t)) -gt 180 ] && echo "WARN: $((now-last_t))s gap — Mac may have slept"; last_t=$now
  pct=$(ioreg -rn AppleSmartBattery | awk -F'= ' '/"CurrentCapacity" =/{print $2; exit}')
  sd=$(pmset -g | awk '/SleepDisabled/{print $2}'); lid=$(ioreg -r -k AppleClamshellState -d 1 | awk -F'= ' '/"AppleClamshellState"/{print $2; exit}')
  rate=$(batt status 2>&1 | awk -F': ' '/Charge rate/{print $2; exit}')
  [ "$sd" != "1" ] && echo "ERROR: SleepDisabled=$sd lid=$lid battery=${pct}%"
  b=$((pct/5)); [ "$b" != "$last_b" ] && { echo "battery ${pct}% rate=$rate lid_closed=$lid sleepBlocked=$sd"; last_b=$b; }
  if [ ! -f "$ST/draining" ]; then echo "drain finished at ${pct}%:"; batt status 2>&1 | grep -E "Use power|No-drain|Upper limit"; tail -1 "$HOME/Library/Application Support/BatteryManager/agent.log"; exit 0; fi
  sleep 60
done
