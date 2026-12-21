#!/bin/bash
# BatteryManager lid helper — runs as root (LaunchDaemon com.batterymanager.helper).
# If "lidAwake" is on: keep the Mac awake with the lid closed while a charger is physically
# attached, including while batt has cut wall power for a drain or calibration. Unplugged =
# normal sleep, so it is safe in a bag. If "lidAwake" is off: normal sleep.
# Argument: path to the user's config.json.
#
# "ExternalConnected" reads No whenever batt cuts wall power, plugged in or not, so it can't
# tell the two apart. "AdapterDetails" keeps the charger's wattage while one is attached
# and is empty once it is unplugged.
CFG="$1"; last=""
charger_attached() { /usr/sbin/ioreg -rn AppleSmartBattery | /usr/bin/grep -qE '"AdapterDetails" = \{[^}]*"Watts"=[1-9]'; }
while :; do
  want=0
  if [ "$(/usr/bin/plutil -extract lidAwake raw -o - "$CFG" 2>/dev/null)" = true ] && charger_attached; then
    want=1
  fi
  cur=$(/usr/bin/pmset -g | /usr/bin/awk '/SleepDisabled/ {print $2}')
  if [ "$want" != "${cur:-0}" ] || [ "$want" != "$last" ]; then
    /usr/bin/pmset -a disablesleep "$want"
    echo "$(date '+%F %T') disablesleep=$want"
    last=$want
  fi
  sleep 5
done
