# BatteryManager

A menu bar app for Apple Silicon MacBooks that keeps the battery healthy, built on
[batt](https://github.com/charlie0129/batt). Designed for a MacBook that stays plugged in
as a server with the lid closed, and for a laptop that is used only now and then.

## What it does

- **Charge limit** (10–100%) with **no-drain**: the Mac runs from wall power and the battery sits idle at the limit.
- **Drain to limit**: lowers the battery to a new limit on battery power with the charger still plugged in, then restores wall power.
- **Lid closed, stay awake** while the charger is attached (normal sleep when unplugged). The built-in display is switched off while the lid is closed.
- **Calibration** every 1–12 months, catching up if the Mac was off on the due date.
- **Notifications** via macOS and [ntfy](https://ntfy.sh).
- **Restore Mac defaults**: removes everything and returns to normal macOS behaviour.

## How it fits together

| Piece | Runs as | Job |
|---|---|---|
| `BatteryManager.app` | user | Settings window + menu bar; writes `config.json` |
| `scripts/bm-agent.sh` | user (LaunchAgent `com.batterymanager.agent`) | Applies the config to batt, drains, calibrates, notifies |
| `scripts/bm-helper.sh` | root (LaunchDaemon `com.batterymanager.helper`) | Lid-closed stay-awake (`pmset disablesleep`) |
| `scripts/bm-user.sh`, `scripts/bm-root.sh` | user / root | Install and uninstall; usable over SSH |

Settings: `~/Library/Application Support/BatteryManager/config.json`. Agent log is next to it;
helper log is `/var/log/batterymanager-helper.log`.

macOS reports "battery" and "charger disconnected" while batt has cut wall power, so the lid
helper also stays awake whenever `batt adapter status` says the adapter is disabled.

## Build

Needs Xcode Command Line Tools and Homebrew.

```sh
./build.sh            # builds build/BatteryManager.app (ad-hoc signed)
./build.sh --install  # also installs to /Applications
```

SwiftPM's default build system fails with only the Command Line Tools, so `build.sh` uses
`--build-system native`. SwiftUI's `@State` macro also needs Xcode, so view state lives in the
`Manager` model instead.

## Install

Open the app → **Setup** → **Install** (asks for the admin password once).

Over SSH, after copying the app to `/Applications`:

```sh
R=/Applications/BatteryManager.app/Contents/Resources
brew install batt
bash $R/bm-user.sh install $R
sudo bash $R/bm-root.sh install "$USER" "$HOME/Library/Application Support/BatteryManager/config.json" $R
```

This app was first called BatteryKeeper. Installing migrates an existing BatteryKeeper setup
(settings, state, background services). Over SSH, finish with `bash $R/bm-user.sh cleanup-legacy`
to remove the old settings folder.

## Security notes

- **Admin access.** Installing asks for the administrator password once, to set up the lid
  helper. That helper runs as root and only toggles `pmset disablesleep`.
- **Homebrew path.** The lid helper runs `/opt/homebrew/bin/batt`, which your user account can
  write to (Homebrew's normal layout). Anything running as you could replace that file. batt's
  own root service already relies on the same path, so BatteryManager adds no new exposure,
  but it is a trust boundary to be aware of.
- **Installer scripts.** The admin step runs `bm-root.sh` from inside the app bundle. Install
  only a copy of the app you built or received from a trusted source.
- **Lid closed with sleep blocked.** While the charger is attached (or batt has cut wall power
  for a drain or calibration), the Mac will not sleep, even with the lid shut. Unplugging
  restores normal sleep. Do not put it in a bag while it is draining or calibrating.
- **ntfy topics.** Topics on ntfy.sh are public to anyone who knows the name. Use a random
  topic ("New random topic" in the app); messages only contain battery levels and status.
- **Signing.** Builds are ad-hoc signed, so macOS warns the first time the app is opened on
  another Mac.
- **No data leaves the Mac** except notifications you enable (ntfy), and settings stay in
  `~/Library/Application Support/BatteryManager`.

## Licence

Proprietary. Copyright (c) 2026 Srikant Lanka. All rights reserved. See [LICENSE](LICENSE).
No use, copying, modification or distribution without written permission.
