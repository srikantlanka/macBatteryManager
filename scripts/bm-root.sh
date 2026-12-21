#!/bin/bash
# BatteryManager root setup (run as root).
#   bm-root.sh install <user> <config.json path> <resources-dir>   lid helper daemon + start batt service
#   bm-root.sh uninstall                                            remove helper, restore sleep, stop batt service
set -u
[ "$(id -u)" = 0 ] || { echo "ERROR: must run as root"; exit 1; }
DEST="/Library/Application Support/BatteryManager"; PL=/Library/LaunchDaemons/com.batterymanager.helper.plist
BREW=/opt/homebrew/bin/brew; BATT=/opt/homebrew/bin/batt
legacy() {  # older lid helpers: the hand-made one from the first setup, and the app's former name
  launchctl bootout system/com.local.lidawake 2>/dev/null
  rm -f /Library/LaunchDaemons/com.local.lidawake.plist /usr/local/libexec/lidawake.sh
  launchctl bootout system/com.batterykeeper.helper 2>/dev/null
  rm -f /Library/LaunchDaemons/com.batterykeeper.helper.plist
  rm -rf "/Library/Application Support/BatteryKeeper"
}
case "${1:-}" in
install)
  USERNAME="$2"; CFG="$3"; RES="$4"
  legacy
  mkdir -p "$DEST"
  /usr/bin/install -o root -g wheel -m 755 "$RES/bm-helper.sh" "$DEST/bm-helper.sh"
  cat > "$PL" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>com.batterymanager.helper</string>
  <key>ProgramArguments</key><array><string>$DEST/bm-helper.sh</string><string>$CFG</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>/var/log/batterymanager-helper.log</string>
  <key>StandardErrorPath</key><string>/var/log/batterymanager-helper.log</string>
</dict></plist>
PLIST
  chown root:wheel "$PL"; chmod 644 "$PL"
  launchctl bootout system/com.batterymanager.helper 2>/dev/null
  launchctl bootstrap system "$PL" || { echo "ERROR: could not start the lid helper"; exit 1; }
  if ! "$BATT" status >/dev/null 2>&1; then
    (cd / && "$BREW" services start batt) || { echo "ERROR: could not start the batt service"; exit 1; }
  fi
  echo "OK: lid helper installed for $USERNAME, batt service running"
  ;;
uninstall)
  launchctl bootout system/com.batterymanager.helper 2>/dev/null
  rm -f /Library/LaunchDaemons/com.batterymanager.helper.plist
  rm -rf "/Library/Application Support/BatteryManager"
  legacy
  /usr/bin/pmset -a disablesleep 0
  (cd / && "$BREW" services stop batt) >/dev/null 2>&1
  echo "OK: lid helper removed, normal sleep restored, batt service stopped"
  ;;
*) echo "usage: $0 install <user> <config> <resources> | uninstall"; exit 64;;
esac
