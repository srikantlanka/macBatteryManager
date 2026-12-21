#!/bin/bash
# BatteryManager lid helper — runs as root (LaunchDaemon com.batterymanager.helper).
# If "lidAwake" is on: keep the Mac awake with the lid closed while a charger is physically
# attached, including while batt has cut wall power for a drain or calibration. Unplugged =
# normal sleep, so it is safe in a bag. If "lidAwake" is off: normal sleep.
# Settings are shared by every account: /Library/Preferences/BatteryManager/config.json
#
# "ExternalConnected" reads No whenever batt cuts wall power, plugged in or not, so it can't
# tell the two apart. "AdapterDetails" keeps the charger's wattage while one is attached
# and is empty once it is unplugged.
#
# With sleep blocked, macOS skips its usual lid-close shutdown and leaves the built-in display
# on until the display-sleep timer runs out. So while the Mac is kept awake with the lid
# closed, turn the display off right away and again every 5 minutes (something may wake it).
CFG="/Library/Preferences/BatteryManager/config.json"; last=""; lid_was_closed=false; display_off_at=0
charger_attached() { /usr/sbin/ioreg -rn AppleSmartBattery | /usr/bin/grep -qE '"AdapterDetails" = \{[^}]*"Watts"=[1-9]'; }
lid_closed() { /usr/sbin/ioreg -r -k AppleClamshellState -d 1 | /usr/bin/grep -q '"AppleClamshellState" = Yes'; }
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

  if [ "$want" = 1 ] && lid_closed; then
    now=$(date +%s)
    if ! $lid_was_closed || [ $((now - display_off_at)) -ge 300 ]; then
      /usr/bin/pmset displaysleepnow
      $lid_was_closed || echo "$(date '+%F %T') lid closed: display off"
      display_off_at=$now
    fi
    lid_was_closed=true
  else
    lid_was_closed=false
  fi
  sleep 5
done
