#!/usr/bin/env bash
set -euo pipefail

SCRIPT_PATH="${BASH_SOURCE[0]:-${0}}"
SCRIPT_DIR="$(cd "$(dirname "${SCRIPT_PATH}")" && pwd)"
ROOT_DIR="${SCRIPT_DIR}"
TAURI_DIR="${SCRIPT_DIR}/ui-tauri-react/src-tauri"
RUNTIME_INSTALL_DIR="/usr/local/libexec/zenbook-duo"
SYSTEM_SERVICE_NAME="zenbook-duo-rust-daemon.service"
LIFECYCLE_SERVICE_NAME="zenbook-duo-rust-lifecycle.service"
USER_SERVICE_NAME="zenbook-duo-session-agent.service"
LOGIN_LAYOUT_SERVICE_NAME="zenbook-duo-login-layout.service"
SYSTEM_SLEEP_HOOK_PATH="/usr/lib/systemd/system-sleep/zenbook-duo-rust-lifecycle"
SYSTEM_SLEEP_HOOK_DIR="$(dirname "${SYSTEM_SLEEP_HOOK_PATH}")"

TARGET_USER="${USER:-}"
if [ "${EUID}" = "0" ]; then
  if [ -n "${SUDO_USER:-}" ] && [ "${SUDO_USER}" != "root" ]; then
    TARGET_USER="${SUDO_USER}"
  else
    echo "ERROR: install-rust-runtime.sh must be launched from a real user session." >&2
    exit 1
  fi
fi

TARGET_UID="$(id -u "${TARGET_USER}" 2>/dev/null || true)"
if [ -z "${TARGET_UID}" ]; then
  echo "ERROR: failed to resolve target user '${TARGET_USER}'" >&2
  exit 1
fi
TARGET_GID="$(id -g "${TARGET_USER}" 2>/dev/null || true)"
if [ -z "${TARGET_GID}" ]; then
  echo "ERROR: failed to resolve primary group for '${TARGET_USER}'" >&2
  exit 1
fi
TARGET_HOME="$(getent passwd "${TARGET_USER}" 2>/dev/null | cut -d: -f6)"
if [ -z "${TARGET_HOME}" ]; then
  echo "ERROR: failed to resolve home directory for '${TARGET_USER}'" >&2
  exit 1
fi

die() {
  echo "ERROR: $*" >&2
  exit 1
}

systemctl_output_means_manager_unreachable() {
  case "$1" in
    *"Failed to connect to bus"*|*"System has not been booted with systemd"*|*"Failed to connect to system scope bus"*|*"Failed to connect to user scope bus"*)
      return 0
      ;;
  esac
  return 1
}

emit_systemctl_failure() {
  local manager="$1"
  local command_display="$2"
  local output="${3:-}"

  if systemctl_output_means_manager_unreachable "${output}"; then
    echo "ERROR: ${manager} systemd manager is unavailable; cannot run: ${command_display}" >&2
  else
    echo "ERROR: command failed: ${command_display}" >&2
  fi
  if [ -n "${output}" ]; then
    printf '%s\n' "${output}" | sed 's/^/  systemctl: /' >&2
  fi
}

run_system_systemctl() {
  local output=""
  if ! output="$(sudo systemctl --system "$@" 2>&1)"; then
    emit_systemctl_failure "The system" "sudo systemctl --system $*" "${output}"
    if systemctl_output_means_manager_unreachable "${output}"; then
      echo "Make sure this machine is booted with systemd and that 'sudo systemctl status' works, then rerun ./install.sh." >&2
    fi
    exit 1
  fi
  if [ -n "${output}" ]; then
    printf '%s\n' "${output}"
  fi
}

# Restart a system service. On failure, print what the service itself logged and
# return non-zero instead of exiting, so the installer still restarts the session agent.
restart_system_service_reporting() {
  local unit="$1"
  local output=""
  if output="$(sudo systemctl --system restart "${unit}" 2>&1)"; then
    return 0
  fi
  emit_systemctl_failure "The system" "sudo systemctl --system restart ${unit}" "${output}"
  if systemctl_output_means_manager_unreachable "${output}"; then
    echo "Make sure this machine is booted with systemd and that 'sudo systemctl status' works, then rerun ./install.sh." >&2
    exit 1
  fi
  echo "${unit} failed to start. Its last log lines:" >&2
  sudo journalctl --system -u "${unit}" -n 15 --no-pager -o cat 2>&1 | sed 's/^/  journal: /' >&2 || true
  return 1
}

run_user_systemctl() {
  local runtime_dir="/run/user/${TARGET_UID}"
  local bus_address="unix:path=${runtime_dir}/bus"

  if [ "${TARGET_USER}" = "${USER:-}" ] && [ "${EUID}" != "0" ]; then
    XDG_RUNTIME_DIR="${runtime_dir}" \
      DBUS_SESSION_BUS_ADDRESS="${bus_address}" \
      systemctl --user "$@"
    return
  fi

  sudo -u "${TARGET_USER}" \
    XDG_RUNTIME_DIR="${runtime_dir}" \
    DBUS_SESSION_BUS_ADDRESS="${bus_address}" \
    systemctl --user "$@"
}

run_user_systemctl_checked() {
  local output=""
  if ! output="$(run_user_systemctl "$@" 2>&1)"; then
    emit_systemctl_failure "The ${TARGET_USER} user" "systemctl --user $*" "${output}"
    echo "Run the installer from an active desktop login where 'systemctl --user status' works, then rerun ./install.sh." >&2
    exit 1
  fi
  if [ -n "${output}" ]; then
    printf '%s\n' "${output}"
  fi
}

ensure_system_manager_available() {
  local output=""
  if ! output="$(sudo systemctl --system show --property=Version --value 2>&1)"; then
    emit_systemctl_failure "The system" "sudo systemctl --system show --property=Version --value" "${output}"
    echo "Make sure this machine is booted with systemd and that 'sudo systemctl status' works, then rerun ./install.sh." >&2
    exit 1
  fi
}

ensure_user_manager_available() {
  local runtime_dir="/run/user/${TARGET_UID}"
  local bus_path="${runtime_dir}/bus"
  local output=""

  if [ ! -d "${runtime_dir}" ]; then
    die "The systemd user runtime directory is missing for ${TARGET_USER}: ${runtime_dir}. Log in as ${TARGET_USER} and rerun ./install.sh from that desktop session."
  fi

  if [ ! -S "${bus_path}" ]; then
    die "The systemd user bus is missing for ${TARGET_USER}: ${bus_path}. Log in as ${TARGET_USER} and rerun ./install.sh from that desktop session."
  fi

  if ! output="$(run_user_systemctl show-environment 2>&1)"; then
    emit_systemctl_failure "The ${TARGET_USER} user" "systemctl --user show-environment" "${output}"
    echo "Run the installer from an active desktop login where 'systemctl --user status' works, then rerun ./install.sh." >&2
    exit 1
  fi
}

import_user_environment() {
  run_user_systemctl import-environment DISPLAY WAYLAND_DISPLAY NIRI_SOCKET HYPRLAND_INSTANCE_SIGNATURE XDG_CURRENT_DESKTOP XDG_SESSION_DESKTOP DESKTOP_SESSION XDG_SESSION_TYPE >/dev/null 2>&1 || true

  if command -v dbus-update-activation-environment >/dev/null 2>&1; then
    if [ "${TARGET_USER}" = "${USER:-}" ] && [ "${EUID}" != "0" ]; then
      XDG_RUNTIME_DIR="/run/user/${TARGET_UID}" \
        DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${TARGET_UID}/bus" \
        dbus-update-activation-environment --systemd DISPLAY WAYLAND_DISPLAY NIRI_SOCKET HYPRLAND_INSTANCE_SIGNATURE XDG_CURRENT_DESKTOP XDG_SESSION_DESKTOP DESKTOP_SESSION XDG_SESSION_TYPE >/dev/null 2>&1 || true
    else
      sudo -u "${TARGET_USER}" \
        XDG_RUNTIME_DIR="/run/user/${TARGET_UID}" \
        DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${TARGET_UID}/bus" \
        dbus-update-activation-environment --systemd DISPLAY WAYLAND_DISPLAY NIRI_SOCKET HYPRLAND_INSTANCE_SIGNATURE XDG_CURRENT_DESKTOP XDG_SESSION_DESKTOP DESKTOP_SESSION XDG_SESSION_TYPE >/dev/null 2>&1 || true
    fi
  fi
}

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "ERROR: Missing required command: $1" >&2
    exit 1
  }
}

need_cmd systemctl
ensure_system_manager_available
ensure_user_manager_available

PREBUILT_DIR="${ZENBOOK_DUO_PREBUILT_DIR:-}"
if [ -n "${PREBUILT_DIR}" ]; then
  RUNTIME_SRC_DIR="${PREBUILT_DIR}/libexec/zenbook-duo"
  OSD_SRC="${RUNTIME_SRC_DIR}/zenbook-duo-osd.qml"
  LOGIN_LAYOUT_SRC="${RUNTIME_SRC_DIR}/zenbook-duo-login-layout"
  if [ -f "${RUNTIME_SRC_DIR}/zenbook-duo-uninstall" ]; then
    UNINSTALL_SRC="${RUNTIME_SRC_DIR}/zenbook-duo-uninstall"
  else
    UNINSTALL_SRC="${ROOT_DIR}/uninstall.sh"
  fi
  for binary in \
    zenbook-duo-daemon \
    zenbook-duo-session-agent \
    zenbook-duo-lifecycle \
    zenbook-duo-usb-remap-helper; do
    [ -x "${RUNTIME_SRC_DIR}/${binary}" ] || die "Prebuilt runtime is missing ${binary}"
  done
  [ -f "${OSD_SRC}" ] || die "Prebuilt runtime is missing zenbook-duo-osd.qml"
  [ -f "${LOGIN_LAYOUT_SRC}" ] || die "Prebuilt runtime is missing zenbook-duo-login-layout"
  [ -f "${UNINSTALL_SRC}" ] || die "Prebuilt runtime is missing zenbook-duo-uninstall and no repo copy of uninstall.sh is available"
  echo "Installing prebuilt Rust runtime binaries from ${RUNTIME_SRC_DIR}..."
else
  need_cmd cargo
  if [ ! -f "${TAURI_DIR}/Cargo.toml" ]; then
    echo "ERROR: Could not find Tauri crate at ${TAURI_DIR}" >&2
    exit 1
  fi

  echo "Building Rust runtime binaries..."
  cargo build --release \
    --manifest-path "${TAURI_DIR}/Cargo.toml" \
    --bin zenbook-duo-daemon \
    --bin zenbook-duo-session-agent \
    --bin zenbook-duo-lifecycle \
    --bin zenbook-duo-usb-remap-helper

  RUNTIME_SRC_DIR="${TAURI_DIR}/target/release"
  OSD_SRC="${TAURI_DIR}/resources/zenbook-duo-osd.qml"
  LOGIN_LAYOUT_SRC="${ROOT_DIR}/zenbook-duo-login-layout.sh"
  UNINSTALL_SRC="${ROOT_DIR}/uninstall.sh"
  echo "Installing Rust runtime binaries..."
fi

sudo mkdir -p "${RUNTIME_INSTALL_DIR}"
for binary in \
  zenbook-duo-daemon \
  zenbook-duo-session-agent \
  zenbook-duo-lifecycle \
  zenbook-duo-usb-remap-helper; do
  sudo install -m 0755 "${RUNTIME_SRC_DIR}/${binary}" "${RUNTIME_INSTALL_DIR}/${binary}"
done
sudo install -m 0644 "${OSD_SRC}" "${RUNTIME_INSTALL_DIR}/zenbook-duo-osd.qml"
sudo install -m 0755 "${LOGIN_LAYOUT_SRC}" "${RUNTIME_INSTALL_DIR}/zenbook-duo-login-layout"
sudo install -m 0755 "${UNINSTALL_SRC}" /usr/local/bin/zenbook-duo-uninstall

echo "Installed Rust runtime versions:"
for binary in \
  zenbook-duo-daemon \
  zenbook-duo-session-agent \
  zenbook-duo-lifecycle \
  zenbook-duo-usb-remap-helper; do
  if [ -n "${PREBUILT_DIR}" ]; then
    "${RUNTIME_INSTALL_DIR}/${binary}" --version \
      || die "Prebuilt ${binary} cannot run on this system (check glibc compatibility); rerun the installer with --source to build locally."
  else
    "${RUNTIME_INSTALL_DIR}/${binary}" --version || true
  fi
done

echo "Installing Rust runtime services..."
cat <<EOF | sudo tee "/etc/systemd/system/${SYSTEM_SERVICE_NAME}" >/dev/null
[Unit]
Description=Zenbook Duo Rust Daemon
After=network.target

[Service]
Type=simple
ExecStart=${RUNTIME_INSTALL_DIR}/zenbook-duo-daemon
Environment=ZENBOOK_DUO_HOME=${TARGET_HOME}
Environment=ZENBOOK_DUO_USER=${TARGET_USER}
Environment=ZENBOOK_DUO_UID=${TARGET_UID}
Environment=ZENBOOK_DUO_GID=${TARGET_GID}
Restart=on-failure
RestartSec=1

[Install]
WantedBy=multi-user.target
EOF

cat <<EOF | sudo tee "/etc/systemd/system/${LIFECYCLE_SERVICE_NAME}" >/dev/null
[Unit]
Description=Zenbook Duo Rust Lifecycle Handler
DefaultDependencies=no
Before=shutdown.target
After=multi-user.target

[Service]
Type=oneshot
ExecStart=${RUNTIME_INSTALL_DIR}/zenbook-duo-lifecycle boot
ExecStop=${RUNTIME_INSTALL_DIR}/zenbook-duo-lifecycle shutdown
RemainAfterExit=yes
TimeoutStartSec=10
TimeoutStopSec=10

[Install]
WantedBy=multi-user.target
EOF

cat <<EOF | sudo tee "/etc/systemd/user/${USER_SERVICE_NAME}" >/dev/null
[Unit]
Description=Zenbook Duo Session Agent
ConditionUser=!gdm
After=graphical-session.target
StartLimitIntervalSec=0

[Service]
Type=simple
ExecStart=${RUNTIME_INSTALL_DIR}/zenbook-duo-session-agent
Restart=on-failure
RestartSec=2
TimeoutStopSec=5
Environment=DBUS_SESSION_BUS_ADDRESS=unix:path=%t/bus

[Install]
WantedBy=default.target
EOF

cat <<EOF | sudo tee "/etc/systemd/system/${LOGIN_LAYOUT_SERVICE_NAME}" >/dev/null
[Unit]
Description=Zenbook Duo Login Screen Display Layout
After=local-fs.target
Before=display-manager.service

[Service]
Type=oneshot
Environment=ZENBOOK_DUO_HOME=${TARGET_HOME}
ExecStart=${RUNTIME_INSTALL_DIR}/zenbook-duo-login-layout

[Install]
WantedBy=graphical.target
EOF

sudo mkdir -p "${SYSTEM_SLEEP_HOOK_DIR}"
sudo rm -f "${SYSTEM_SLEEP_HOOK_PATH}"
sudo ln -sfn "${RUNTIME_INSTALL_DIR}/zenbook-duo-lifecycle" "${SYSTEM_SLEEP_HOOK_PATH}"

sudo systemctl disable zenbook-duo.service 2>/dev/null || true
sudo systemctl stop zenbook-duo.service 2>/dev/null || true
sudo rm -f /usr/lib/systemd/system-sleep/duo

run_system_systemctl daemon-reload
run_system_systemctl enable "${LOGIN_LAYOUT_SERVICE_NAME}"
run_system_systemctl restart "${LOGIN_LAYOUT_SERVICE_NAME}"
run_system_systemctl enable "${SYSTEM_SERVICE_NAME}"
run_system_systemctl enable "${LIFECYCLE_SERVICE_NAME}"
run_system_systemctl restart "${SYSTEM_SERVICE_NAME}"
LIFECYCLE_RESTART_FAILED=0
restart_system_service_reporting "${LIFECYCLE_SERVICE_NAME}" || LIFECYCLE_RESTART_FAILED=1

ensure_user_manager_available
run_user_systemctl_checked daemon-reload
import_user_environment
run_user_systemctl disable zenbook-duo-user.service >/dev/null 2>&1 || true
run_user_systemctl stop zenbook-duo-user.service >/dev/null 2>&1 || true
run_user_systemctl_checked enable "${USER_SERVICE_NAME}"
run_user_systemctl_checked restart "${USER_SERVICE_NAME}"

if [ "${LIFECYCLE_RESTART_FAILED}" = "1" ]; then
  echo "ERROR: the daemon and session agent now run the new version, but ${LIFECYCLE_SERVICE_NAME} failed (see its log lines above)." >&2
  exit 1
fi

echo "Rust runtime services installed."
