#!/bin/bash
# BatteryManager steps that must run as a normal user (Homebrew refuses to run as root).
#   bm-user.sh install       install batt with Homebrew if it is missing
#   bm-user.sh remove-batt   brew uninstall batt
# Everything else is system-wide; see bm-root.sh.
set -u
BREW=/opt/homebrew/bin/brew; BATT=/opt/homebrew/bin/batt
case "${1:-}" in
install)
  if [ -x "$BATT" ]; then echo "OK: batt already installed"; exit 0; fi
  [ -x "$BREW" ] || { echo "ERROR: Homebrew is not installed (https://brew.sh)"; exit 2; }
  [ -w "$("$BREW" --prefix)/Cellar" ] || { echo "ERROR: Homebrew belongs to another account; install batt from that account"; exit 1; }
  "$BREW" install batt && echo "OK: batt installed" || { echo "ERROR: brew install batt failed"; exit 1; }
  ;;
remove-batt)
  [ -x "$BREW" ] && "$BREW" uninstall batt && echo "OK: batt uninstalled"
  ;;
*) echo "usage: $0 install | remove-batt"; exit 64;;
esac
