# Zenbook Duo Linux

**Fork of [zakstam/zenbook-duo-linux](https://github.com/zakstam/zenbook-duo-linux), focused on CachyOS/Arch + KDE Plasma on the ASUS Zenbook Duo 2024 (UX8406MA).**

> [!NOTE]
> This fork keeps the upstream Linux support for the Duo's detachable keyboard, dual screens, brightness, backlight, touch and hotkeys, and adds extra KDE-focused features on top.

### What this fork adds

- **KDE screen selector OSD** — `Super+P` cycles both/top/bottom screens; `F8` moves the active window to the second screen.
- **KDE power modes** — `Shift+Super+P` cycles Eco, Equilibrated, Supremacy and RAW with safety fallbacks.
- **KDE battery OSD** — `Shift+Super+B` opens Normal, AC only and Long session modes without changing policy until a tile is clicked.
- **Display fixes** — arbitrary scale values (default `1.75`), KDE refresh-rate parsing, numeric mode IDs, and 120 Hz support.
- **Theme polish** — custom palette support and no default-theme flash on startup.
- **Release builds** — GitHub Actions builds `.deb`, `.rpm` and a prebuilt runtime/UI tarball; the installer can use them directly.

<p align="center">
  <img src="screenshots/control-panel.png" alt="Zenbook Duo Control" width="760">
</p>

## Contents

- [Supported laptops](#supported-laptops)
- [Install](#install)
- [Features](#features)
- [Prebuilt builds](#prebuilt-builds)
- [Zenbook Duo 2026 setup](#zenbook-duo-2026-ux8407aa-setup)
- [Troubleshooting](#troubleshooting)
- [Uninstall](#uninstall)
- [Contributing](#contributing)

---

## Supported laptops

| Model | Status |
|---|---|
| Zenbook Duo 2024 (UX8406MA) | **Primary target** |
| Zenbook Duo 2025 (UX8406CA) | Supported upstream |
| Zenbook Duo 2026 (UX8407AA) | Supported with [extra setup](#zenbook-duo-2026-ux8407aa-setup) |

- **Primary environment:** CachyOS/Arch, KDE Plasma Wayland, UX8406MA.
- **Also supported:** GNOME Wayland, niri, Hyprland; Fedora, Debian/Ubuntu, Arch-based distros.
- **Not supported:** X11 sessions, other compositors, atomic distros (Bazzite/Silverblue).

---

## Install

> [!TIP]
> The default install mode uses **prebuilt release binaries** from GitHub Releases — no Rust, Node or C/C++ build tools needed.

```bash
curl -fsSL https://raw.githubusercontent.com/craciu25yt/zenbook-duo-linux/main/install.sh | bash
```

The script asks whether to use **prebuilt** or **build from source**, then asks for default keyboard backlight, screen scale (any value `0.5–4.0`, default `1.75`) and USB media keys.

> [!IMPORTANT]
> After the first install, log out and back in once. Re-running the installer updates in place; pressing Enter keeps saved settings.

Options (append to `bash -s --`):

- `--prebuilt` — use the latest GitHub Release bundle.
- `--source` — build the runtime and Control app locally.
- `--skip-ui` — skip the Control app.
- `--no-usb-media-remap` — disable USB media keys by default.

**What it changes:** installs runtime dependencies (`usbutils`, `iio-sensor-proxy`, `upower`, `pactl`, desktop display tool), adds a keyboard udev rule, installs the daemon/lifecycle system services and user session agent, stores settings in `~/.config/zenbook-duo`, and installs `zenbook-duo-uninstall` in `/usr/local/bin`.

Prefer a manual setup script? Clone the repo, run `./setup-gnome.sh`, `./setup-kde.sh`, `./setup-niri.sh` or `./setup-hyprland.sh`, then `./install-ui.sh`.

---

## Features

- **Displays:** turns the second screen on/off when the keyboard detaches/attaches over USB or Bluetooth; keeps external screens in place; auto-rotates while detached.
- **Audio / keyboard:** syncs brightness, drives the backlight and media keys, supports per-screen touch toggles and detached keyboard battery warnings.
- **UX8406MA keys:** `Fn+Esc` toggles F-keys/media keys; the mic-mute LED follows the mic; function keys can be remapped under **Controls → Function Keys**.
- **KDE shortcuts:** `Super+P` opens the screen selector; `F8` moves the active window to the second panel.
- **Power modes:** `Shift+Super+P` cycles **Eco / Equilibrated / Supremacy / RAW**.

  > [!CAUTION]
  > RAW requires AC power and ≥40% battery. It never writes a charge threshold below the current battery level and falls back to Supremacy on AC loss or below 30%.

- **Battery modes:** `Shift+Super+B` opens **Normal / AC only / Long session**; Long session limit is configurable 70–95% (default 75%) under **Settings → Power**.
- **Display Layout:** drag screens, enter any scale `0.5–4.0`, choose KDE refresh rates (60/120 Hz on the internal panels), and save profiles.
- **Control Panel:** status, settings, themes, logs, events and diagnostics. GNOME users can optionally add [Zenbook Duo GNOME Tools](https://github.com/Antonskt/zenbook-duo-gnome-tools).

---

## Prebuilt builds

GitHub Actions runs checks on every push/PR and builds release artifacts from the **Build** workflow:

- **`.deb` / `.rpm` packages** — Control Panel UI only. Install the runtime first with the installer, then install the package.
- **`zenbook-duo-linux-x86_64.tar.gz`** — runtime binaries, Control app, OSD resources, desktop assets and uninstaller. The installer's prebuilt option downloads this automatically.

Download tagged builds from [Releases](https://github.com/craciu25yt/zenbook-duo-linux/releases).

---

## Zenbook Duo 2026 (UX8407AA) setup

> [!WARNING]
> Stock kernel and firmware have bugs on this model. Complete these steps before installing.

1. **Kernel:** apply the Port B TCSS power and ghost RT722 audio patches from [zenbook-duo26-Ubuntu26.04](https://github.com/therealarnold666/zenbook-duo26-Ubuntu26.04) (use only its patches). On Arch-based systems, add them to your kernel PKGBUILD and hold the kernel with `IgnorePkg` in `/etc/pacman.conf`.
2. **Kernel command line:**
   ```
   video=eDP-1:panel_orientation=upside_down xe.enable_psr=0 xe.enable_psr2_sel_fetch=0 xe.enable_panel_replay=0 xe.enable_dpcd_backlight=3
   ```
   Do not add `xe.enable_dsb=0`; it causes flicker on wake.
3. **Auto-rotation firmware:** extract the ASUS-signed `ish_ptl.bin` from ASUS's Windows Intel Integrated Sensor Solution Driver package and install it as `/usr/lib/firmware/intel/ish/ish_ptl.bin.zst` (back up the original). Reboot and confirm `accel_3d` appears under `/sys/bus/iio/devices/`.
4. **KDE rotation:** enable **Settings → Flip sensor left/right** in the Control app and set Screen Rotation to **Manual** for both screens in KDE Display & Monitor. The top screen showing “Rotated 180°” is correct.
5. **Login screen layout:** the installer enables `zenbook-duo-login-layout.service` for `plasmalogin` or `sddm`. To refresh manually:
   ```bash
   sudo install -Dm644 -o sddm -g sddm ~/.config/kwinoutputconfig.json /var/lib/sddm/.config/kwinoutputconfig.json
   ```
   For `plasmalogin`, use `/var/lib/plasmalogin/.config/kwinoutputconfig.json` and `plasmalogin:plasmalogin`.

---

## Troubleshooting

> [!TIP]
> The Control app's **Logs** and **Events** pages show the same diagnostics as `journalctl`.

- **Docking/undocking does nothing:**
  ```bash
  systemctl status zenbook-duo-rust-daemon.service
  systemctl --user status zenbook-duo-session-agent.service
  journalctl -u zenbook-duo-rust-daemon.service -f
  ```
- **Wrong layout after login/unlock/resume:** rerun the installer inside the desktop session, then log out and back in.
- **F-keys not working while docked:** press `Fn+Esc` on UX8406MA; otherwise bind `zenbook-duo-control --toggle-remap-pause` (or use **Pause** in the app) to toggle plain F-keys.
- **Old Fn remap after upgrade:**
  ```bash
  sudo rm -f /etc/udev/hwdb.d/90-zenbook-duo-keyboard.hwdb
  sudo systemd-hwdb update
  sudo udevadm trigger
  ```

Still stuck? [Open an issue](https://github.com/craciu25yt/zenbook-duo-linux/issues) with your model, distro, desktop and daemon log.

---

## Uninstall

No clone needed. The installer puts `zenbook-duo-uninstall` in `/usr/local/bin`, or use the installer itself remotely:

```bash
zenbook-duo-uninstall
```

```bash
curl -fsSL https://raw.githubusercontent.com/craciu25yt/zenbook-duo-linux/main/install.sh | bash -s -- --uninstall
```

Options:

- `--keep-ui` — keep the Control app.
- `--keep-config` — keep `~/.config/zenbook-duo`.

Older installs added you to the `input` group; remove it with `sudo gpasswd -d "$USER" input`.

---

## Contributing

Architecture, checks and maintainer rules are in [AGENTS.md](AGENTS.md).
