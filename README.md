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

There is one setup per Mac, shared by every account: the battery belongs to the whole Mac, so
whichever account opens the app sees and changes the same settings, and everything keeps
running whoever is logged in (or nobody).

| Piece | Runs as | Job |
|---|---|---|
| `BatteryManager.app` | any admin account | Settings window + menu bar; writes the shared `config.json` |
| `scripts/bm-agent.sh` | root (LaunchDaemon `com.batterymanager.agent`) | Applies the settings to batt, drains, calibrates, notifies |
| `scripts/bm-helper.sh` | root (LaunchDaemon `com.batterymanager.helper`) | Lid-closed stay-awake (`pmset disablesleep`), display off with the lid closed |
| `scripts/bm-root.sh` | root | Install, migrate older setups, uninstall; usable over SSH |
| `scripts/bm-user.sh` | user | Installs batt with Homebrew (Homebrew refuses to run as root) |

| Path | Owner | Contents |
|---|---|---|
| `/Library/Preferences/BatteryManager/config.json` | root:admin, 664 | Settings, including ntfy; any admin can edit |
| `/Library/Application Support/BatteryManager/` | root only | The two scripts above and their state |
| `/var/log/batterymanager-agent.log`, `-helper.log` | root | Logs |

The scripts that run as root live in a root-only folder, apart from the admin-editable settings,
so that a program running as an admin cannot swap them out. The agent re-reads the settings
within about 5 seconds of a change, so the app never needs admin rights to apply them.

macOS reports "charger disconnected" while batt has cut wall power, plugged in or not. The
charger's wattage in `AdapterDetails` stays while one is physically attached, so that is what
decides whether a drain may start and whether the lid helper keeps the Mac awake.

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
bash $R/bm-user.sh install                 # batt via Homebrew, if missing
sudo bash $R/bm-root.sh install $R [old-settings.json]
```

Installing migrates older setups: per-account BatteryManager installs (from every account on
the Mac) and the app's former name, BatteryKeeper. Existing shared settings are always kept.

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
- **Shared settings.** Any administrator account on the Mac can change the settings, including
  the ntfy topic. Standard accounts can view them but not change them.
- **No data leaves the Mac** except notifications you enable (ntfy).

## Licence

Proprietary. Copyright (c) 2026 Srikant Lanka. All rights reserved. See [LICENSE](LICENSE).
No use, copying, modification or distribution without written permission.
