# Zenbook Duo Linux

Linux support for the ASUS Zenbook Duo's detachable keyboard, dual screens, brightness, backlight, touch and hotkeys.

![Zenbook Duo Control](sc.png)

## Contents

- [Supported laptops](#supported-laptops)
- [Install](#install)
- [Features](#features)
- [Prebuilt builds](#prebuilt-builds)
- [Zenbook Duo 2026 setup](#zenbook-duo-2026-ux8407aa-setup)
- [Troubleshooting](#troubleshooting)
- [Uninstall](#uninstall)
- [Contributing](#contributing)

## Supported laptops

| Model | Status |
|---|---|
| Zenbook Duo 2024 (UX8406MA) | Supported |
| Zenbook Duo 2025 (UX8406CA) | Supported |
| Zenbook Duo 2026 (UX8407AA) | Supported with [extra setup](#zenbook-duo-2026-ux8407aa-setup) |

- **Desktops:** GNOME (Wayland), KDE Plasma (Wayland), niri, Hyprland. One install follows whichever desktop you log into.
- **Distros:** systems with `dnf`, `apt`, or `pacman` (Fedora, Debian/Ubuntu, Arch/CachyOS).
- **Not supported:** X11 sessions, other compositors, atomic distros (Bazzite/Silverblue). Airplane mode is not handled.

## Install

Requires `systemd`, internet access, sudo, and `git` (or `curl` and `tar`). Run inside your desktop session:

```bash
curl -fsSL https://raw.githubusercontent.com/craciu25yt/zenbook-duo-linux/main/install.sh | bash
```

The installer prompts whether to use **prebuilt release binaries** (default; no Rust/Node/build tools needed) or **build from source**. Then it asks for default keyboard backlight, screen scale (any value from 0.5 to 4.0, default 1.75), and USB media keys. After the first install, log out and back in once. Re-running updates in place; pressing Enter keeps saved settings.

Options: append to `bash -s --`:

- `--prebuilt` — install the latest GitHub Release bundle (skips build tools).
- `--source` — build the runtime and Control app from source.
- `--skip-ui` — skip the Control app.
- `--no-usb-media-remap` — disable USB media keys by default.

Otherwise clone the repo, run `./setup-gnome.sh`, `./setup-kde.sh`, `./setup-niri.sh`, or `./setup-hyprland.sh` for your desktop, then run `./install-ui.sh` for the Control app.

**What it changes:** installs `usbutils`, `iio-sensor-proxy`, `upower`, `pactl`, and your desktop's display tool; adds a udev rule for the keyboard; installs the daemon/lifecycle system services and the user session agent; stores settings in `~/.config/zenbook-duo`.

## Features

- Turns the second screen on when the keyboard is detached and off when attached, over USB or Bluetooth; keeps external displays in place.
- Auto-rotates while detached; turns the top screen for the person opposite in flat mode.
- Syncs brightness, drives the keyboard backlight and media keys, and supports per-screen touch toggles.
- UX8406MA keyboard: `Fn+Esc` toggles F-keys/media keys; the mic-mute LED follows the mic; detached keyboard battery warnings.
- KDE: `Super+P` opens the screen selector and `F8` moves the active window to the second screen.
- KDE: `Shift+Super+P` cycles power modes **Eco / Equilibrated / Supremacy / RAW**; `Shift+Super+B` opens battery modes **Normal / AC only / Long session**. RAW requires AC and ≥40% battery, never writes a charge limit below the current charge, and falls back to Supremacy on AC loss or below 30%.
- Display Layout page: drag screens, pick any scale from 0.5 to 4.0, choose KDE refresh rates (including 120 Hz), and save profiles.
- Control Panel with status, settings, themes, logs, events and diagnostics. GNOME users can add the optional [Zenbook Duo GNOME Tools](https://github.com/Antonskt/zenbook-duo-gnome-tools) extension.

## Prebuilt builds

GitHub Actions runs tests on every push/PR and publishes release builds from the **Build** workflow:

- **Control Panel packages (`.deb`, `.rpm`):** UI only — install the runtime first with the installer above, then install the package.
- **Linux bundle tarball:** runtime binaries, Control app, OSD resources and desktop assets. The installer's prebuilt option downloads this automatically; it can also be unpacked manually or used for packaging.

Download tagged builds from [Releases](https://github.com/craciu25yt/zenbook-duo-linux/releases).

## Zenbook Duo 2026 (UX8407AA) setup

Stock kernel/firmware needs fixes on this model. Tested on CachyOS with KDE Plasma and a patched 7.2-rc5 kernel.

1. **Kernel:** apply the Port B TCSS power and ghost RT722 audio patches from [zenbook-duo26-Ubuntu26.04](https://github.com/therealarnold666/zenbook-duo26-Ubuntu26.04) (use only its patches). On Arch-based systems, add them to your kernel PKGBUILD and hold the kernel with `IgnorePkg` in `/etc/pacman.conf`.
2. **Kernel command line:**
   ```
   video=eDP-1:panel_orientation=upside_down xe.enable_psr=0 xe.enable_psr2_sel_fetch=0 xe.enable_panel_replay=0 xe.enable_dpcd_backlight=3
   ```
   Do not add `xe.enable_dsb=0`; it causes flicker on wake.
3. **Auto-rotation firmware:** extract the ASUS-signed `ish_ptl.bin` from ASUS's Windows Intel Integrated Sensor Solution Driver package and install it as `/usr/lib/firmware/intel/ish/ish_ptl.bin.zst` (back up the original). Reboot and check `accel_3d` appears under `/sys/bus/iio/devices/`. Package updates may restore the broken file.
4. **KDE rotation:** enable **Settings → Flip sensor left/right** in the Control app, and set Screen Rotation to **Manual** for both screens in KDE Display & Monitor. The top screen showing “Rotated 180°” there is correct.
5. **Login screen layout:** the installer enables `zenbook-duo-login-layout.service` to copy `~/.config/kwinoutputconfig.json` for `plasmalogin` or `sddm`. To refresh it manually:
   ```bash
   sudo install -Dm644 -o sddm -g sddm ~/.config/kwinoutputconfig.json /var/lib/sddm/.config/kwinoutputconfig.json
   ```
   For `plasmalogin`, use `/var/lib/plasmalogin/.config/kwinoutputconfig.json` and `plasmalogin:plasmalogin`.

## Troubleshooting

- **Docking/undocking does nothing:** check the services and logs:
  ```bash
  systemctl status zenbook-duo-rust-daemon.service
  systemctl --user status zenbook-duo-session-agent.service
  journalctl -u zenbook-duo-rust-daemon.service -f
  ```
  The Control app's **Logs** and **Events** pages show the same information.
- **Wrong layout after login/unlock/resume:** rerun the installer inside the desktop session, then log out and back in.
- **F-keys not working while docked:** press `Fn+Esc` on UX8406MA; otherwise bind `zenbook-duo-control --toggle-remap-pause` (or use **Pause** in the app) to toggle plain F-keys.
- **Old Fn remap after upgrade:**
  ```bash
  sudo rm -f /etc/udev/hwdb.d/90-zenbook-duo-keyboard.hwdb
  sudo systemd-hwdb update
  sudo udevadm trigger
  ```

Still stuck? [Open an issue](https://github.com/craciu25yt/zenbook-duo-linux/issues) with your model, distro, desktop and daemon log.

## Uninstall

```bash
git clone https://github.com/craciu25yt/zenbook-duo-linux.git
cd zenbook-duo-linux
./uninstall.sh
```

This removes services, rules, old sudoers entries, the Control app and settings. Add `--keep-ui` to keep the app or `--keep-config` to keep `~/.config/zenbook-duo`. Older installs added you to the `input` group; remove it with `sudo gpasswd -d "$USER" input`.

## Contributing

Architecture, checks and maintainer rules are in [AGENTS.md](AGENTS.md).

Contributors: [Antonskt](https://github.com/Antonskt), [AnabolicRoo](https://github.com/AnabolicRoo), [thew1nt3rsoldier](https://github.com/thew1nt3rsoldier).
