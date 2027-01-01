#!/usr/bin/env bash
set -euo pipefail

SCRIPT_PATH=""
if [ "${#BASH_SOURCE[@]}" -gt 0 ]; then SCRIPT_PATH="${BASH_SOURCE[0]}"; fi
if [ -n "${SCRIPT_PATH}" ] && [ "${SCRIPT_PATH}" != "bash" ] && [ "${SCRIPT_PATH}" != "-" ] && [ -f "${SCRIPT_PATH}" ]; then
  SCRIPT_DIR="$(cd "$(dirname "${SCRIPT_PATH}")" && pwd)"
else
  SCRIPT_DIR="$(pwd)"; fi
REPO_URL="https://github.com/craciu25yt/zenbook-duo-linux.git"
ARCHIVE_URL="https://github.com/craciu25yt/zenbook-duo-linux/archive/refs/heads/main.tar.gz"
PREBUILT_BUNDLE_URL="https://github.com/craciu25yt/zenbook-duo-linux/releases/latest/download/zenbook-duo-linux-x86_64.tar.gz"
UNINSTALL_URL="https://raw.githubusercontent.com/craciu25yt/zenbook-duo-linux/main/uninstall.sh"

usage() {
  cat <<'EOF'
install.sh - unified installer for Zenbook Duo Linux

Usage:
  ./install.sh [install-options...] [-- setup-script-args...]

Examples:
  ./install.sh
  ./install.sh --prebuilt
  ./install.sh --source
  ./install.sh --skip-ui
  ./install.sh --no-usb-media-remap
  ./install.sh --uninstall
  ./install.sh --uninstall --keep-config
  ./install.sh -- --no-usb-media-remap
  sudo -E ./install.sh

By default the installer asks whether to install prebuilt release binaries (no build
tools needed) or build from source. --prebuilt and --source skip that prompt.
--uninstall runs the uninstaller without needing a cloned repo; --keep-ui and
--keep-config are passed through to it.

This script auto-detects GNOME, KDE Plasma, Hyprland, or Niri, runs the matching setup
script, then installs the Zenbook Duo Control UI unless --skip-ui is passed.
EOF
}

ensure_repo_checkout() {
  if [ -f "${SCRIPT_DIR}/setup-gnome.sh" ] && [ -f "${SCRIPT_DIR}/setup-common.sh" ] && [ -f "${SCRIPT_DIR}/install-ui.sh" ]; then
    printf '%s\n' "${SCRIPT_DIR}"
    return 0
  fi

  local temp_dir
  temp_dir="$(mktemp -d -t zenbook-duo-linux.XXXXXX)"

  if command -v git >/dev/null 2>&1; then
    echo "Downloading zenbook-duo-linux..." >&2
    git clone --depth 1 "${REPO_URL}" "${temp_dir}" >/dev/null 2>&1
    printf '%s\n' "${temp_dir}"
    return 0
  fi

  if command -v curl >/dev/null 2>&1 && command -v tar >/dev/null 2>&1; then
    echo "Downloading zenbook-duo-linux..." >&2
    curl -fsSL "${ARCHIVE_URL}" | tar -xz -C "${temp_dir}" --strip-components=1
    printf '%s\n' "${temp_dir}"
    return 0
  fi

  echo "ERROR: Could not download the repository automatically." >&2
  echo "Install one of these first, then try again: git or (curl and tar)." >&2
  exit 1
}

lower() {
  printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]'
}

contains_token() {
  local haystack=" ${1:-} "
  local needle="${2:-}"
  [[ "${haystack}" == *" ${needle} "* ]]
}

pick_desktop() {
  local current_desktop_raw="${XDG_CURRENT_DESKTOP:-}"
  local desktop_session_raw="${DESKTOP_SESSION:-}"
  local session_desktop_raw="${XDG_SESSION_DESKTOP:-}"

  local current_desktop
  local desktop_session
  local session_desktop
  current_desktop="$(lower "${current_desktop_raw}")"
  desktop_session="$(lower "${desktop_session_raw}")"
  session_desktop="$(lower "${session_desktop_raw}")"

  # XDG_CURRENT_DESKTOP is set by the running desktop itself; the other two can
  # be left over from a previous login, so they only count when it is empty.
  local values=("${current_desktop//:/ }")
  if [ -z "${current_desktop}" ]; then
    values=("${desktop_session}" "${session_desktop}")
  fi

  local detected=()
  for value in "${values[@]}"; do
    [ -n "${value}" ] || continue
    if contains_token "${value}" "gnome"; then
      detected+=("gnome")
    fi
    if contains_token "${value}" "kde" || contains_token "${value}" "plasma"; then
      detected+=("kde")
    fi
    if contains_token "${value}" "niri"; then
      detected+=("niri")
    fi
    if contains_token "${value}" "hyprland" || contains_token "${value}" "hypr"; then
      detected+=("hyprland")
    fi
  done

  local unique=()
  local item
  for item in "${detected[@]:-}"; do
    [ -n "${item}" ] || continue
    local seen=false
    local existing
    for existing in "${unique[@]:-}"; do
      if [ "${existing}" = "${item}" ]; then
        seen=true
        break
      fi
    done
    if [ "${seen}" = false ]; then
      unique+=("${item}")
    fi
  done

  if [ "${#unique[@]}" -eq 1 ]; then
    printf '%s\n' "${unique[0]}"
    return 0
  fi

  echo "ERROR: Could not confidently detect a supported desktop session." >&2
  echo "Detected environment values:" >&2
  echo "  XDG_CURRENT_DESKTOP=${current_desktop_raw:-<empty>}" >&2
  echo "  DESKTOP_SESSION=${desktop_session_raw:-<empty>}" >&2
  echo "  XDG_SESSION_DESKTOP=${session_desktop_raw:-<empty>}" >&2
  echo >&2
  echo "Run one of these manually instead:" >&2
  echo "  ./setup-gnome.sh" >&2
  echo "  ./setup-kde.sh" >&2
  echo "  ./setup-niri.sh" >&2
  echo "  ./setup-hyprland.sh" >&2
  return 1
}

fail() {
  echo "ERROR: $*" >&2
  exit 1
}

prompt_install_mode() {
  if [ "${INSTALL_MODE:-}" = "prebuilt" ] || [ "${INSTALL_MODE:-}" = "source" ]; then
    return 0
  fi
  local reply=""
  if [ -r /dev/tty ]; then
    read -r -p "Install prebuilt binaries (no build tools) or build from source? [P/s] (default: P): " reply </dev/tty || true
  fi
  case "${reply:-p}" in
    [sS]|source|build|b)
      INSTALL_MODE="source"
      ;;
    [pP]|prebuilt|pre-built)
      INSTALL_MODE="prebuilt"
      ;;
    *)
      echo "Unknown choice '${reply}'; using prebuilt." >&2
      INSTALL_MODE="prebuilt"
      ;;
  esac
  echo "Install mode: ${INSTALL_MODE}"
}

download_prebuilt_bundle() {
  local dest="$1"
  local archive="${dest}/zenbook-duo-linux.tar.gz"
  echo "Downloading prebuilt release bundle..."
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL --retry 2 -o "${archive}" "${PREBUILT_BUNDLE_URL}" || fail "Could not download prebuilt release from ${PREBUILT_BUNDLE_URL}; use --source to build locally"
  elif command -v wget >/dev/null 2>&1; then
    wget -O "${archive}" "${PREBUILT_BUNDLE_URL}" || fail "Could not download prebuilt release from ${PREBUILT_BUNDLE_URL}; use --source to build locally"
  else
    fail "Prebuilt install needs curl or wget; use --source to build locally"
  fi
  tar -xzf "${archive}" -C "${dest}" || fail "Could not extract prebuilt release bundle"
  [ -x "${dest}/zenbook-duo-linux/bin/zenbook-duo-control" ] || fail "Prebuilt bundle is missing zenbook-duo-control"
  [ -x "${dest}/zenbook-duo-linux/libexec/zenbook-duo/zenbook-duo-daemon" ] || fail "Prebuilt bundle is missing the runtime daemon"
}

run_uninstall() {
  if [ -f "${SCRIPT_DIR}/uninstall.sh" ] && [ -f "${SCRIPT_DIR}/setup-common.sh" ]; then
    bash "${SCRIPT_DIR}/uninstall.sh" "${UNINSTALL_ARGS[@]+"${UNINSTALL_ARGS[@]}"}"
    return $?
  fi
  if [ -x /usr/local/bin/zenbook-duo-uninstall ]; then
    /usr/local/bin/zenbook-duo-uninstall "${UNINSTALL_ARGS[@]+"${UNINSTALL_ARGS[@]}"}"
    return $?
  fi
  echo "Downloading uninstaller..."
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL "${UNINSTALL_URL}" | bash -s -- "${UNINSTALL_ARGS[@]+"${UNINSTALL_ARGS[@]}"}"
  elif command -v wget >/dev/null 2>&1; then
    wget -qO- "${UNINSTALL_URL}" | bash -s -- "${UNINSTALL_ARGS[@]+"${UNINSTALL_ARGS[@]}"}"
  else
    fail "Uninstall needs curl or wget (or the installed zenbook-duo-uninstall script)."
  fi
}

# --- main ---

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
  usage
  exit 0
fi

INSTALL_UI=true
INSTALL_MODE="${ZENBOOK_DUO_INSTALL_MODE:-}"
UNINSTALL=false
SAW_INSTALL_ONLY=false
UNINSTALL_ARGS=()
SETUP_ARGS=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    -h|--help)
      usage
      exit 0
      ;;
    --uninstall)
      UNINSTALL=true
      shift
      ;;
    --keep-ui|--keep-config)
      UNINSTALL_ARGS+=("$1")
      shift
      ;;
    --skip-ui)
      INSTALL_UI=false
      SAW_INSTALL_ONLY=true
      shift
      ;;
    --prebuilt)
      INSTALL_MODE=prebuilt
      SAW_INSTALL_ONLY=true
      shift
      ;;
    --source|--build-from-source)
      INSTALL_MODE=source
      SAW_INSTALL_ONLY=true
      shift
      ;;
    --)
      shift
      SETUP_ARGS+=("$@")
      break
      ;;
    *)
      SETUP_ARGS+=("$1")
      shift
      ;;
  esac
done

if [ "${UNINSTALL}" = true ]; then
  if [ "${#SETUP_ARGS[@]}" -gt 0 ]; then
    fail "Unsupported argument for --uninstall: ${SETUP_ARGS[0]} (only --keep-ui and --keep-config are supported)"
  fi
  if [ "${SAW_INSTALL_ONLY}" = true ]; then
    fail "--uninstall cannot be combined with install-only options"
  fi
  run_uninstall
  exit 0
fi
if [ "${#UNINSTALL_ARGS[@]}" -gt 0 ]; then
  fail "--keep-ui and --keep-config are only valid with --uninstall"
fi

prompt_install_mode
desktop="$(pick_desktop)"
repo_dir="$(ensure_repo_checkout)"
repo_dir_is_temp=false
if [ "${repo_dir}" != "${SCRIPT_DIR}" ] && [[ "${repo_dir}" == /tmp/* || "${repo_dir}" == /var/tmp/* || "${repo_dir}" == /private/tmp/* ]]; then
  repo_dir_is_temp=true
fi
prebuilt_tmp=""
cleanup() {
  if [ "${repo_dir_is_temp}" = true ]; then
    rm -rf "${repo_dir}"
  fi
  if [ -n "${prebuilt_tmp}" ]; then
    rm -rf "${prebuilt_tmp}"
  fi
}
trap cleanup EXIT

export ZENBOOK_DUO_INSTALL_MODE="${INSTALL_MODE}"
if [ "${INSTALL_MODE}" = "prebuilt" ]; then
  if [ -n "${ZENBOOK_DUO_PREBUILT_DIR:-}" ]; then
    [ -x "${ZENBOOK_DUO_PREBUILT_DIR}/bin/zenbook-duo-control" ] || fail "ZENBOOK_DUO_PREBUILT_DIR is not a valid prebuilt bundle"
    [ -x "${ZENBOOK_DUO_PREBUILT_DIR}/libexec/zenbook-duo/zenbook-duo-daemon" ] || fail "ZENBOOK_DUO_PREBUILT_DIR is missing the runtime"
  else
    prebuilt_tmp="$(mktemp -d -t zenbook-duo-prebuilt.XXXXXX)"
    download_prebuilt_bundle "${prebuilt_tmp}"
    export ZENBOOK_DUO_PREBUILT_DIR="${prebuilt_tmp}/zenbook-duo-linux"
  fi
  echo "Using prebuilt binaries from ${ZENBOOK_DUO_PREBUILT_DIR}"
else
  unset ZENBOOK_DUO_PREBUILT_DIR
fi

case "${desktop}" in
  gnome)
    setup_script="${repo_dir}/setup-gnome.sh"
    ;;
  kde)
    setup_script="${repo_dir}/setup-kde.sh"
    ;;
  niri)
    setup_script="${repo_dir}/setup-niri.sh"
    ;;
  hyprland)
    setup_script="${repo_dir}/setup-hyprland.sh"
    ;;
  *)
    echo "ERROR: Unsupported desktop target: ${desktop}" >&2
    exit 1
    ;;
esac

echo "Detected desktop: ${desktop}"
echo "Running $(basename "${setup_script}")..."
if [ -r /dev/tty ]; then
  "${setup_script}" "${SETUP_ARGS[@]}" </dev/tty
else
  "${setup_script}" "${SETUP_ARGS[@]}"
fi

# The session agent follows whichever desktop is running, so one install
# serves every desktop; Hyprland also gets its session-environment snippet
# when it is installed but this install runs from another desktop.
if [ "${desktop}" != "hyprland" ] && command -v Hyprland >/dev/null 2>&1; then
  echo "Hyprland is installed too; adding its session snippet..."
  "${repo_dir}/setup-hyprland.sh" --snippet-only || echo "WARNING: could not add the Hyprland session snippet." >&2
fi

if [ "${INSTALL_UI}" = true ]; then
  echo "Running install-ui.sh..."
  if [ -r /dev/tty ]; then
    "${repo_dir}/install-ui.sh" </dev/tty
  else
    "${repo_dir}/install-ui.sh"
  fi
else
  echo "Skipping UI install (--skip-ui)."
fi

echo
echo "If this is a fresh install, log out and back in once."
