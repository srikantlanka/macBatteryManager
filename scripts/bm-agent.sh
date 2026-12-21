#!/bin/bash
# BatteryManager agent — runs as root (LaunchDaemon com.batterymanager.agent), one per Mac.
# The battery belongs to the whole Mac, so there is one set of settings for every account:
#   /Library/Preferences/BatteryManager/config.json   (any admin can edit it via the app)
# About every minute, and within 5 s of a settings change, it: applies the limit and no-drain
# to batt, runs requested drains, starts the periodic calibration (catching up if the Mac was
# off on the due date), and sends notifications (ntfy, and macOS to whoever is at the screen).
CFG="/Library/Preferences/BatteryManager/config.json"
ST="/Library/Application Support/BatteryManager/state"; mkdir -p "$ST"
BATT=/opt/homebrew/bin/batt

log() { echo "$(date '+%F %T') $*"; }
cfg() { local v; v=$(/usr/bin/plutil -extract "$1" raw -o - "$CFG" 2>/dev/null) && echo "$v" || echo "$2"; }
num() { [[ "$1" =~ ^[0-9]+$ ]] && echo "$1" || echo "$2"; }
cfg_mtime() { stat -f %m "$CFG" 2>/dev/null || echo 0; }

notify() {  # notify <title> <message>
  log "notify: $1 — $2"
  if [ "$(cfg ntfy.enabled false)" = true ]; then
    local url; url=$(cfg ntfy.url "")
    case "$url" in
      https://*|http://*) /usr/bin/curl -fsS -m 20 -H "Title: $1" -H "Tags: battery" --data-binary "$2" "$url" >/dev/null || log "ntfy send failed" ;;
      "") ;;
      *) log "ntfy url is not http(s); not sending" ;;
    esac
  fi
  if [ "$(cfg macNotifications true)" = true ]; then
    local user uid
    user=$(stat -f %Su /dev/console 2>/dev/null)
    if [ -n "$user" ] && [ "$user" != root ] && uid=$(id -u "$user" 2>/dev/null); then
      /bin/launchctl asuser "$uid" /usr/bin/sudo -u "$user" /usr/bin/osascript \
        -e 'on run argv' -e 'display notification (item 2 of argv) with title (item 1 of argv)' -e 'end run' \
        "$1" "$2" >/dev/null 2>&1
    fi
  fi
}

# Wait up to $1 seconds, returning early when the settings file changes.
wait_or_change() {
  local m; m=$(cfg_mtime)
  for _ in $(seq $(( $1 / 5 ))); do sleep 5; [ "$(cfg_mtime)" != "$m" ] && return; done
}

[ -f "$ST/cal-last-run" ] || date +%F > "$ST/cal-last-run"   # first calibration one period from now

fail=0
while :; do
  # Skip the round if the settings can't be read (missing, or mid-write) rather than act on defaults.
  if ! /usr/bin/plutil -extract managementEnabled raw -o - "$CFG" >/dev/null 2>&1; then
    log "settings unreadable: $CFG"; wait_or_change 60; continue
  fi
  st=$($BATT status 2>&1)
  if [ $? -ne 0 ] || echo "$st" | grep -q "daemon not running"; then
    fail=$((fail+1)); [ $fail -eq 10 ] && notify "BatteryManager problem" "The batt service has not responded for 10 minutes."
    wait_or_change 60; continue
  fi
  [ $fail -ge 10 ] && notify "BatteryManager" "The batt service is responding again."
  fail=0

  enabled=$(cfg managementEnabled true)
  pct=$(/usr/sbin/ioreg -rn AppleSmartBattery | /usr/bin/awk -F'= ' '/"CurrentCapacity" =/ {print $2; exit}'); pct=$(num "$pct" 0)
  # Charger physically attached? "AdapterDetails" keeps its wattage even while batt cuts wall
  # power ("ExternalConnected" then reads No either way).
  plugged=false
  /usr/sbin/ioreg -rn AppleSmartBattery | grep -qE '"AdapterDetails" = \{[^}]*"Watts"=[1-9]' && plugged=true
  adapter_off=false; echo "$st" | grep -q "Use power adapter: ✘" && adapter_off=true
  phase=$($BATT calibration status 2>&1 | /usr/bin/awk -F': *' '$1=="Phase" {print $2; exit}')

  want_limit=100; want_nd=false
  if [ "$enabled" = true ]; then
    want_limit=$(num "$(cfg chargeLimit 50)" 50); want_nd=$(cfg noDrain true)
    { [ "$want_limit" -lt 10 ] || [ "$want_limit" -gt 100 ]; } && want_limit=50
  fi

  # 1. Apply limit / no-drain (left alone while a calibration runs; it manages limits itself).
  if [ "$phase" = "Idle" ]; then
    cur_limit=$(echo "$st" | /usr/bin/awk '/Upper limit:/ {gsub("%","",$3); print $3; exit}'); cur_limit=$(num "$cur_limit" 100)
    cur_nd=true; echo "$st" | grep -q "No-drain (powerd): disabled" && cur_nd=false
    if [ "$cur_nd" = true ] && { [ "$want_nd" != true ] || [ "$want_limit" -ge 100 ]; }; then
      log "no-drain off"; $BATT no-drain disable >/dev/null 2>&1
    fi
    if [ "$cur_limit" != "$want_limit" ]; then log "limit $cur_limit -> $want_limit"; $BATT limit "$want_limit" >/dev/null 2>&1; fi
    if [ "$want_nd" = true ] && [ "$cur_nd" = false ] && [ "$want_limit" -lt 100 ]; then
      log "no-drain on"; $BATT no-drain enable >/dev/null 2>&1
    fi
  fi

  # 2. Drain to the limit when requested (the app increments drainRequest).
  req=$(num "$(cfg drainRequest 0)" 0); handled=$(num "$(cat "$ST/drain-handled" 2>/dev/null)" 0)
  if [ -f "$ST/draining" ]; then
    if [ "$enabled" != true ] || [ "$pct" -le "$want_limit" ] || [ "$phase" != "Idle" ]; then
      rm -f "${ST:?}/draining"
      [ "$phase" = "Idle" ] && $BATT adapter enable >/dev/null 2>&1
      if [ "$pct" -le "$want_limit" ]; then notify "Battery drained to ${pct}%" "Wall power restored; battery held at ${want_limit}%."
      else notify "Drain stopped" "Stopped at ${pct}% (management turned off or calibration started)."; fi
    elif ! $adapter_off && $plugged; then
      $BATT adapter disable >/dev/null 2>&1   # resume after a restart / re-plug
    fi
  elif [ "$req" -gt "$handled" ]; then
    echo "$req" > "$ST/drain-handled"
    if [ "$enabled" = true ] && [ "$phase" = "Idle" ] && [ "$pct" -gt "$want_limit" ] && ! $plugged; then
      notify "Drain not started" "Plug in the charger first; on battery the level falls to ${want_limit}% by itself as you use the Mac."
    elif [ "$enabled" = true ] && [ "$phase" = "Idle" ] && [ "$pct" -gt "$want_limit" ]; then
      touch "$ST/draining"; $BATT adapter disable >/dev/null 2>&1
      notify "Draining battery" "From ${pct}% down to ${want_limit}% on battery power; wall power returns automatically."
    fi
  elif $adapter_off && [ "$phase" = "Idle" ]; then
    log "adapter was left disabled; re-enabling"; $BATT adapter enable >/dev/null 2>&1
  fi

  # 3. Calibration: report progress; start when due (first check on/after each period start).
  if [ -n "$phase" ] && [ "$phase" != "Idle" ]; then
    if [ ! -f "$ST/cal-in-progress" ]; then
      touch "$ST/cal-in-progress"; date +%F > "$ST/cal-last-run"; echo "$phase" > "$ST/cal-phase"
      notify "Calibration started" "Phase: $phase, battery ${pct}%. This takes several hours."
    elif [ "$phase" != "$(cat "$ST/cal-phase" 2>/dev/null)" ]; then
      echo "$phase" > "$ST/cal-phase"; notify "Calibration: $phase" "Battery at ${pct}%."
    fi
  elif [ "$phase" = "Idle" ]; then
    if [ -f "$ST/cal-in-progress" ]; then
      rm -f "${ST:?}/cal-in-progress" "${ST:?}/cal-phase"
      notify "Calibration finished" "Battery at ${pct}%; normal limit restored."
    elif [ "$enabled" = true ] && [ "$(cfg calibration.enabled true)" = true ] && [ ! -f "$ST/draining" ] && $plugged; then
      n=$(num "$(cfg calibration.intervalMonths 3)" 3); case $n in 1|2|3|4|6|12) ;; *) n=3;; esac
      y=$(date +%Y); m=$((10#$(date +%m)))
      period_start=$(printf '%s-%02d-01' "$y" $(( (m-1)/n*n + 1 )))
      last=$(cat "$ST/cal-last-run" 2>/dev/null || echo 0000-00-00)
      if [[ "$last" < "$period_start" ]]; then
        t=$(num "$(cfg calibration.dischargeThreshold 15)" 15)
        $BATT calibration discharge-threshold "$t" >/dev/null 2>&1
        if out=$($BATT calibration start 2>&1); then log "calibration started (due since $period_start)"
        else notify "Calibration failed to start" "$out"; date +%F > "$ST/cal-last-run"; fi
      fi
    fi
  fi

  wait_or_change 60
done
