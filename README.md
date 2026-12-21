# BatteryKeeper

A menu bar app for Apple Silicon MacBooks that keeps the battery healthy, built on
[batt](https://github.com/charlie0129/batt). Designed for a MacBook that stays plugged in
as a server with the lid closed, and for a laptop that is used only now and then.

## What it does

- **Charge limit** (10–100%) with **no-drain**: the Mac runs from wall power and the battery sits idle at the limit.
- **Drain to limit**: lowers the battery to a new limit on battery power with the charger still plugged in, then restores wall power.
- **Lid closed, stay awake** while the charger is attached (normal sleep when unplugged).
- **Calibration** every 1–12 months, catching up if the Mac was off on the due date.
- **Notifications** via macOS and [ntfy](https://ntfy.sh).
- **Restore Mac defaults**: removes everything and returns to normal macOS behaviour.

## How it fits together

| Piece | Runs as | Job |
|---|---|---|
| `BatteryKeeper.app` | user | Settings window + menu bar; writes `config.json` |
| `scripts/bk-agent.sh` | user (LaunchAgent `com.batterykeeper.agent`) | Applies the config to batt, drains, calibrates, notifies |
| `scripts/bk-helper.sh` | root (LaunchDaemon `com.batterykeeper.helper`) | Lid-closed stay-awake (`pmset disablesleep`) |
| `scripts/bk-user.sh`, `scripts/bk-root.sh` | user / root | Install and uninstall; usable over SSH |

Settings: `~/Library/Application Support/BatteryKeeper/config.json`. Agent log is next to it;
helper log is `/var/log/batterykeeper-helper.log`.

macOS reports "battery" and "charger disconnected" while batt has cut wall power, so the lid
helper also stays awake whenever `batt adapter status` says the adapter is disabled.

## Build

Needs Xcode Command Line Tools and Homebrew.

```sh
./build.sh            # builds build/BatteryKeeper.app (ad-hoc signed)
./build.sh --install  # also installs to /Applications
```

SwiftPM's default build system fails with only the Command Line Tools, so `build.sh` uses
`--build-system native`. SwiftUI's `@State` macro also needs Xcode, so view state lives in the
`Keeper` model instead.

## Install

Open the app → **Setup** → **Install** (asks for the admin password once).

Over SSH, after copying the app to `/Applications`:

```sh
R=/Applications/BatteryKeeper.app/Contents/Resources
brew install batt
bash $R/bk-user.sh install $R
sudo bash $R/bk-root.sh install "$USER" "$HOME/Library/Application Support/BatteryKeeper/config.json" $R
```
