#!/bin/bash
# BatteryManager user-level setup.
#   bm-user.sh install <resources-dir>     install batt (Homebrew) if missing + the background agent
#   bm-user.sh uninstall [restore-limit]   stop the agent and reset batt (limit, no-drain, adapter)
#   bm-user.sh cleanup-legacy              remove the old BatteryKeeper settings folder (after bm-root.sh install)
#   bm-user.sh remove-batt                 brew uninstall batt
# Over SSH, follow install with: sudo bm-root.sh install "$USER" "<config path>" <resources-dir>
set -u
DIR="$HOME/Library/Application Support/BatteryManager"; LA="$HOME/Library/LaunchAgents"
PL="$LA/com.batterymanager.agent.plist"; DOM="gui/$(id -u)"; BREW=/opt/homebrew/bin/brew; BATT=/opt/homebrew/bin/batt
case "${1:-}" in
install)
  RES="$2"
  # Migrate from the app's former name (BatteryKeeper): stop its agent, carry over settings and state.
  # Its folder stays until the old root lid helper (which reads it) is gone; see cleanup-legacy.
  launchctl bootout "$DOM/com.batterykeeper.agent" 2>/dev/null
  rm -f "${LA:?}/com.batterykeeper.agent.plist"
  OLD="${HOME:?}/Library/Application Support/BatteryKeeper"
  if [ -f "$OLD/config.json" ] && [ ! -f "$DIR/config.json" ]; then
    mkdir -p "$DIR"; cp -Rp "$OLD/config.json" "$OLD/state" "$DIR/" 2>/dev/null; echo "migrated settings from BatteryKeeper"
  fi
  mkdir -p "$DIR/state" "$LA"
  if [ ! -x "$BATT" ]; then
    [ -x "$BREW" ] || { echo "ERROR: Homebrew is not installed (https://brew.sh)"; exit 2; }
    "$BREW" install batt || { echo "ERROR: brew install batt failed"; exit 1; }
  fi
  /usr/bin/install -m 755 "$RES/bm-agent.sh" "$DIR/bm-agent.sh"
  # Remove the hand-made helpers from the first setup (replaced by this agent).
  for old in com.local.batt-calibrate com.local.drain-to-limit; do
    launchctl bootout "$DOM/$old" 2>/dev/null
    rm -f "${LA:?}/${old:?}.plist"
  done
  cat > "$PL" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>com.batterymanager.agent</string>
  <key>ProgramArguments</key><array><string>$DIR/bm-agent.sh</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>$DIR/agent.log</string>
  <key>StandardErrorPath</key><string>$DIR/agent.log</string>
</dict></plist>
PLIST
  launchctl bootout "$DOM/com.batterymanager.agent" 2>/dev/null
  launchctl bootstrap "$DOM" "$PL" || { echo "ERROR: could not start the agent"; exit 1; }
  echo "OK: agent installed"
  ;;
uninstall)
  RESTORE="${2:-80}"
  launchctl bootout "$DOM/com.batterymanager.agent" 2>/dev/null
  rm -f "${PL:?}"
  if "$BATT" status >/dev/null 2>&1; then
    "$BATT" calibration cancel >/dev/null 2>&1
    "$BATT" adapter enable >/dev/null 2>&1
    "$BATT" no-drain disable >/dev/null 2>&1
    "$BATT" limit "$RESTORE" >/dev/null 2>&1
  fi
  rm -rf "${DIR:?}/state"
  rm -f "${DIR:?}/bm-agent.sh"
  echo "OK: agent removed, charge limit set to $RESTORE%"
  ;;
cleanup-legacy)
  # Remove the BatteryKeeper settings folder once its root lid helper is no longer loaded.
  if launchctl print system/com.batterykeeper.helper >/dev/null 2>&1; then
    echo "old lid helper still loaded; keeping the old settings folder"
  else
    rm -rf "${HOME:?}/Library/Application Support/BatteryKeeper" && echo "OK: old BatteryKeeper folder removed"
  fi
  ;;
remove-batt)
  [ -x "$BREW" ] && "$BREW" uninstall batt && echo "OK: batt uninstalled"
  ;;
*) echo "usage: $0 install <resources-dir> | uninstall [restore-limit] | cleanup-legacy | remove-batt"; exit 64;;
esac
