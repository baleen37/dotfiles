#!/usr/bin/env bash
# Prepare tools and the age identity. A Mac without nix-darwin also gets its
# first activation here; after that, `make switch` applies changes.
set -euo pipefail
set +x
cd "$(dirname "${BASH_SOURCE[0]}")"
log() { printf '==> %s\n' "$*"; }
die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}
nix_cmd() { nix --extra-experimental-features 'nix-command flakes' --accept-flake-config "$@"; }
[ "$#" -eq 0 ] || die 'Usage: ./bootstrap.sh'
[ "$(id -u)" -ne 0 ] || die 'run as your normal user; sudo is requested only where needed'
HOST=$(hostname -s)
OS=$(uname -s)
case "$OS/$(uname -m)" in
  Darwin/arm64) NIX_SYSTEM=aarch64-darwin ;;
  Linux/aarch64 | Linux/arm64) NIX_SYSTEM=aarch64-linux ;;
  Linux/x86_64) NIX_SYSTEM=x86_64-linux ;;
  *) die "unsupported platform: $OS/$(uname -m)" ;;
esac
NIX_INSTALLER_URL=https://install.determinate.systems/nix/tag/v3.24.1
NIX_INSTALLER_SHA256=1470fa510a9e3e8d8e03c7dc50f89c22003a0d7077a43486b6a3e97e3dde6160
BREW_INSTALLER_URL=https://raw.githubusercontent.com/Homebrew/install/959bdd728192d78c47287c177796c3d86d111f09/install.sh
BREW_INSTALLER_SHA256=5f333bbe53bc490e51e7ccb1df8779b3dd6ee73a1a7379efda216edb08ccb148

TMP_DIR=$(mktemp -d)
SUDO_KEEPALIVE_PID=
cleanup() {
  if [ -n "$SUDO_KEEPALIVE_PID" ]; then
    kill "$SUDO_KEEPALIVE_PID" 2> /dev/null || true
    wait "$SUDO_KEEPALIVE_PID" 2> /dev/null || true
  fi
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
authorize_install() {
  [ -z "$SUDO_KEEPALIVE_PID" ] || return 0
  log "Authenticate once before installation (sudo access is refreshed until this script exits)"
  sudo -v || die "administrator authentication failed; nothing has been installed"
  (
    while kill -0 "$$" 2> /dev/null; do
      sudo -n -v 2> /dev/null || exit
      sleep 45 &
      wait "$!"
    done
  ) &
  SUDO_KEEPALIVE_PID=$!
}

# fetch_verified <url> <sha256>: download to a temp file, refuse to return it
# unless the hash matches. Callers run the file only after this succeeds.
fetch_verified() {
  local url=$1 want=$2 out got
  out="$TMP_DIR/$(basename "$1")"
  curl --proto '=https' --tlsv1.2 -sSfL "$url" -o "$out" || die "download failed: $url"
  got=$(shasum -a 256 "$out" | cut -d' ' -f1)
  [ "$got" = "$want" ] || die "checksum mismatch for $url (expected $want, got $got)"
  printf '%s\n' "$out"
}

is_debian() {
  [ "$OS" = Linux ] && [ -r /etc/os-release ] && (
    . /etc/os-release
    [ "${ID:-}" = debian ]
  )
}

load_nix() {
  local file
  for file in /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh "$HOME/.nix-profile/etc/profile.d/nix.sh"; do
    command -v nix > /dev/null 2>&1 && return 0
    if [ -r "$file" ]; then
      . "$file"
    fi
  done
}

install_clt() {
  xcode-select -p > /dev/null 2>&1 && return 0
  authorize_install
  log "Installing Xcode Command Line Tools (finish the GUI dialog)"
  xcode-select --install > /dev/null 2>&1 || true
  log "Waiting for Command Line Tools; cancel this script with Ctrl-C if the GUI installation is cancelled"
  until xcode-select -p > /dev/null 2>&1; do
    sleep 5
  done
}

install_nix() {
  load_nix
  command -v nix > /dev/null 2>&1 && return 0
  if [ "$OS" = Darwin ]; then
    authorize_install
  fi
  if [ "$OS" = Darwin ] && [ ! -d /nix ] \
    && sudo -n grep -qx 'nix' /etc/synthetic.conf 2> /dev/null; then
    die "macOS has registered /nix but has not created it. Restart this Mac, then re-run ./bootstrap.sh. Repeating the installer before reboot will fail to mount Nix Store."
  fi
  log "Installing Determinate Nix"
  local installer install_log
  installer=$(fetch_verified "$NIX_INSTALLER_URL" "$NIX_INSTALLER_SHA256")
  install_log=$(mktemp "${TMPDIR:-/tmp}/dotfiles-nix-install.XXXXXX")
  log "Nix installation log: $install_log"
  if ! sh "$installer" install --no-confirm 2>&1 | tee "$install_log"; then
    if [ "$OS" = Darwin ]; then
      printf '%s\n' \
        'For macOS mount/permission errors, review the original error above.' \
        'Full Disk Access may be needed for the terminal app running this script;' \
        'enable it only if indicated, then restart the terminal and re-run ./bootstrap.sh.' \
        'Recovery: https://docs.determinate.systems/troubleshooting/installation-failed-macos/' >&2
    fi
    die "Nix installation failed; full log saved to $install_log"
  fi
  load_nix
  command -v nix > /dev/null 2>&1 || die "nix not on PATH after install; open a new terminal and re-run ./bootstrap.sh"
}

install_brew() {
  [ -x /opt/homebrew/bin/brew ] && return 0
  authorize_install
  log "Installing Homebrew (nix-darwin's homebrew module needs it)"
  local installer
  installer=$(fetch_verified "$BREW_INSTALLER_URL" "$BREW_INSTALLER_SHA256")
  NONINTERACTIVE=1 /bin/bash "$installer"
}

# nix-darwin refuses to replace stock /etc files on its first activation.
# Move them aside, and put back only this run's moves if activation fails.
activate_darwin_first_time() {
  [ ! -x /run/current-system/sw/bin/darwin-rebuild ] || return 0
  authorize_install
  log "Activating nix-darwin for the first time"
  # Build as the user before moving conflicting stock /etc files aside.
  local system
  system=$(nix_cmd build ".#$SYSTEM_ATTR.system" --no-link --print-out-paths)
  # Keep rollback in the authenticated process, independent of sudo expiry.
  sudo -H /bin/bash -s -- "$system" ".#$HOST" << 'ACTIVATE'
set -euo pipefail
moved_files=()
restore_etc() {
  local status=$? file
  if [ "$status" -ne 0 ] && [ -n "${moved_files[*]:-}" ]; then
    for file in "${moved_files[@]}"; do
      if [ ! -e "$file" ] && [ ! -L "$file" ] && [ -f "$file.before-nix-darwin" ]; then
        mv "$file.before-nix-darwin" "$file" \
          || printf 'error: could not restore %s; original remains at %s.before-nix-darwin\n' "$file" "$file" >&2
      fi
    done
  fi
  return "$status"
}
trap restore_etc EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
for file in /etc/bashrc /etc/zshrc /etc/zprofile /etc/nix/nix.custom.conf; do
  if [ -f "$file" ] && [ ! -L "$file" ] \
    && [ ! -e "$file.before-nix-darwin" ] && [ ! -L "$file.before-nix-darwin" ]; then
    moved_files+=("$file")
    mv "$file" "$file.before-nix-darwin"
  fi
done
"$1/sw/bin/darwin-rebuild" switch --flake "$2"
moved_files=()
ACTIVATE
}

if [ "$OS" = Darwin ]; then
  install_clt
fi
install_nix
if [ "$OS" = Darwin ]; then
  SYSTEM_ATTR="darwinConfigurations.\"$HOST\""
  HOME_ATTR="$SYSTEM_ATTR.config.home-manager.users.\"$(id -un)\""
  homebrew_enabled=$(nix_cmd eval --json ".#$SYSTEM_ATTR.config.dotfiles.setup.homebrewRequired") \
    || die "cannot evaluate host '$HOST'; register it in modules/flake/hosts.nix and git add new files"
  if [ "$homebrew_enabled" = true ]; then
    install_brew
  fi
else
  HOME_ATTR="homeConfigurations.\"${HM_USER:-$(id -un)-linux}\".config"
fi
if is_debian; then
  # The native backend needs sops, age and op on PATH.
  nix_cmd shell ".#packages.$NIX_SYSTEM.bootstrap-tools" -c hosts/debian/apply.sh bootstrap
else
  identity=$(nix_cmd build ".#$HOME_ATTR.modules.secrets.prepareIdentity" --no-link --print-out-paths)
  "$identity/bin/dotfiles-identity-prepare"
fi
if [ "$OS" = Darwin ]; then
  # Joining the tailnet is a once-per-Mac step; switch never does it (docs/adr/0005).
  enroll=$(nix_cmd build ".#$SYSTEM_ATTR.config.dotfiles.setup.tailscaleEnroll" --no-link --print-out-paths)
  "$enroll/bin/dotfiles-tailscale-enroll"
  activate_darwin_first_time
fi
log "Bootstrap finished. Apply changes with: make switch"
