#!/bin/bash
# BatteryManager lid helper — runs as root (LaunchDaemon com.batterymanager.helper).
# If "lidAwake" is on: keep the Mac awake with the lid closed while the charger is attached
# (or while batt has cut wall power for a drain/calibration). Unplugged = normal sleep.
# If "lidAwake" is off: normal sleep. Argument: path to the user's config.json.
CFG="$1"; BATT=/opt/homebrew/bin/batt; last=""
while :; do
  want=0
  if [ "$(/usr/bin/plutil -extract lidAwake raw -o - "$CFG" 2>/dev/null)" = true ]; then
    if /usr/sbin/ioreg -rn AppleSmartBattery | /usr/bin/grep -q '"ExternalConnected" = Yes' \
       || $BATT adapter status 2>&1 | /usr/bin/grep -q "adapter is disabled"; then want=1; fi
  fi
  cur=$(/usr/bin/pmset -g | /usr/bin/awk '/SleepDisabled/ {print $2}')
  if [ "$want" != "${cur:-0}" ] || [ "$want" != "$last" ]; then
    /usr/bin/pmset -a disablesleep "$want"
    echo "$(date '+%F %T') disablesleep=$want"
    last=$want
  fi
  sleep 5
done
