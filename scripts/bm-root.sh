#!/bin/bash
# BatteryManager system setup (run as root). One setup per Mac, shared by every account.
#
#   bm-root.sh install <resources-dir> [settings-to-migrate.json]
#       Installs the agent and lid helper as system services, creates the shared settings,
#       migrates older per-account installs (BatteryManager and BatteryKeeper) for every
#       account, and starts the batt service. If shared settings already exist they are kept;
#       otherwise the given settings file (normally the installing account's old one) is used,
#       else defaults.
#   bm-root.sh uninstall [restore-limit] [--remove-settings]
#       Stops everything, resets batt (no-drain off, wall power on, calibration cancelled,
#       charge limit set to restore-limit or the configured restoreLimit), restores normal
#       sleep and stops the batt service. Shared settings are kept unless --remove-settings.
#
# Layout:
#   /Library/Application Support/BatteryManager/   root-only: bm-agent.sh, bm-helper.sh, state/
#   /Library/Preferences/BatteryManager/           admins may write: config.json
# Scripts live in the root-only folder on purpose: root runs them, so a folder that admins can
# write to would let any program running as an admin swap them out.
set -u
[ "$(id -u)" = 0 ] || { echo "ERROR: must run as root"; exit 1; }
APPDIR="/Library/Application Support/BatteryManager"
PREFDIR="/Library/Preferences/BatteryManager"
CFG="$PREFDIR/config.json"
AGENT=com.batterymanager.agent; HELPER=com.batterymanager.helper
BREW=/opt/homebrew/bin/brew; BATT=/opt/homebrew/bin/batt

valid_cfg() { /usr/bin/plutil -extract managementEnabled raw -o - "$1" >/dev/null 2>&1; }

write_daemon() {  # write_daemon <label> <script> <log>
  cat > "/Library/LaunchDaemons/$1.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$1</string>
  <key>ProgramArguments</key><array><string>/bin/bash</string><string>$APPDIR/$2</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>$3</string>
  <key>StandardErrorPath</key><string>$3</string>
</dict></plist>
PLIST
  chown root:wheel "/Library/LaunchDaemons/$1.plist"; chmod 644 "/Library/LaunchDaemons/$1.plist"
}

# Older setups: the hand-made lid helper, the BatteryKeeper helper, and per-account agents
# (BatteryManager and BatteryKeeper) in every account.
remove_legacy() {
  launchctl bootout system/com.local.lidawake 2>/dev/null
  rm -f /Library/LaunchDaemons/com.local.lidawake.plist /usr/local/libexec/lidawake.sh
  launchctl bootout system/com.batterykeeper.helper 2>/dev/null
  rm -f /Library/LaunchDaemons/com.batterykeeper.helper.plist
  rm -rf "/Library/Application Support/BatteryKeeper"
  for home in /Users/*; do
    [ -d "$home/Library" ] || continue
    uid=$(id -u "$(basename "$home")" 2>/dev/null) || continue
    for label in com.batterymanager.agent com.batterykeeper.agent; do
      launchctl bootout "gui/$uid/$label" 2>/dev/null
      rm -f "${home:?}/Library/LaunchAgents/$label.plist"
    done
    rm -rf "${home:?}/Library/Application Support/BatteryKeeper" "${home:?}/Library/Application Support/BatteryManager"
  done
}

case "${1:-}" in
install)
  RES="${2:?usage: bm-root.sh install <resources-dir> [settings.json]}"
  MIGRATE="${3:-}"
  [ -x "$BATT" ] || { echo "ERROR: batt is not installed (brew install batt)"; exit 1; }

  mkdir -p "$APPDIR/state" "$PREFDIR"
  chown root:wheel "$APPDIR" "$APPDIR/state"; chmod 755 "$APPDIR" "$APPDIR/state"
  chown root:admin "$PREFDIR"; chmod 775 "$PREFDIR"

  # Shared settings: keep existing; else migrate (with its state); else defaults.
  if ! valid_cfg "$CFG"; then
    if [ -n "$MIGRATE" ] && valid_cfg "$MIGRATE"; then
      cp "$MIGRATE" "$CFG"
      old_state="$(dirname "$MIGRATE")/state"
      [ -f "$old_state/cal-last-run" ] && cp "$old_state/cal-last-run" "$APPDIR/state/"
      echo "migrated settings from $MIGRATE"
    else
      cat > "$CFG" <<'JSON'
{
  "managementEnabled" : true,
  "chargeLimit" : 50,
  "noDrain" : true,
  "lidAwake" : false,
  "macNotifications" : true,
  "restoreLimit" : 80,
  "drainRequest" : 0,
  "calibration" : { "enabled" : true, "intervalMonths" : 3, "dischargeThreshold" : 15 },
  "ntfy" : { "enabled" : false, "url" : "" }
}
JSON
      echo "created default settings"
    fi
  fi
  chown root:admin "$CFG"; chmod 664 "$CFG"
  # Treat any drain already requested in the settings as handled, so installing never starts one.
  [ -f "$APPDIR/state/drain-handled" ] || \
    /usr/bin/plutil -extract drainRequest raw -o - "$CFG" > "$APPDIR/state/drain-handled" 2>/dev/null || echo 0 > "$APPDIR/state/drain-handled"
  [ -f "$APPDIR/state/cal-last-run" ] || date +%F > "$APPDIR/state/cal-last-run"

  remove_legacy

  for s in bm-agent.sh bm-helper.sh; do
    /usr/bin/install -o root -g wheel -m 755 "$RES/$s" "$APPDIR/$s"
  done
  write_daemon "$AGENT" bm-agent.sh /var/log/batterymanager-agent.log
  write_daemon "$HELPER" bm-helper.sh /var/log/batterymanager-helper.log
  for label in "$AGENT" "$HELPER"; do
    launchctl bootout "system/$label" 2>/dev/null
    launchctl bootstrap system "/Library/LaunchDaemons/$label.plist" || { echo "ERROR: could not start $label"; exit 1; }
  done

  if ! "$BATT" status >/dev/null 2>&1; then
    (cd / && "$BREW" services start batt) || { echo "ERROR: could not start the batt service"; exit 1; }
  fi
  echo "OK: BatteryManager installed for this Mac (settings: $CFG)"
  ;;

uninstall)
  RESTORE="${2:-}"
  [[ "$RESTORE" =~ ^[0-9]+$ ]] || RESTORE=$(/usr/bin/plutil -extract restoreLimit raw -o - "$CFG" 2>/dev/null)
  [[ "$RESTORE" =~ ^[0-9]+$ ]] || RESTORE=80
  for label in "$AGENT" "$HELPER"; do
    launchctl bootout "system/$label" 2>/dev/null
    rm -f "/Library/LaunchDaemons/$label.plist"
  done
  if "$BATT" status >/dev/null 2>&1; then
    "$BATT" calibration cancel >/dev/null 2>&1
    "$BATT" adapter enable >/dev/null 2>&1
    "$BATT" no-drain disable >/dev/null 2>&1
    "$BATT" limit "$RESTORE" >/dev/null 2>&1
  fi
  remove_legacy
  rm -rf "/Library/Application Support/BatteryManager"
  /usr/bin/pmset -a disablesleep 0
  (cd / && "$BREW" services stop batt) >/dev/null 2>&1
  for a in "$@"; do [ "$a" = "--remove-settings" ] && rm -rf "/Library/Preferences/BatteryManager"; done
  echo "OK: removed; charge limit set to $RESTORE%, normal sleep restored, batt service stopped"
  ;;

*) echo "usage: $0 install <resources-dir> [settings.json] | uninstall [restore-limit] [--remove-settings]"; exit 64;;
esac
