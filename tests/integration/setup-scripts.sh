#!/usr/bin/env bash
# Exercise bootstrap.sh with synthetic secrets and external-command doubles.
set -euo pipefail
repo=$1
workspace=$(mktemp -d)
cleanup() {
  local status=$?
  if [ "$status" -ne 0 ] && [ -f "$workspace/output" ]; then
    cat "$workspace/output" >&2
  fi
  rm -rf "$workspace"
  exit "$status"
}
trap cleanup EXIT
mkdir -p "$workspace/repo/scripts/lib" "$workspace/repo/hosts/debian" "$workspace/tools/bin" "$workspace/bin" "$workspace/etc/nix"
cp "$repo/scripts/lib/identity.py" "$workspace/repo/scripts/lib/"
stub_shell=$(command -v bash)
# Redirect every host path bootstrap touches into the workspace.
sed -e "s@/etc/os-release@$workspace/os-release@g" \
  -e "s@/run/current-system@$workspace/current-system@g" \
  -e "s@/etc/bashrc /etc/zshrc /etc/zprofile /etc/nix/nix.custom.conf@$workspace/etc/bashrc $workspace/etc/zshrc $workspace/etc/zprofile $workspace/etc/nix/nix.custom.conf@" \
  -e "s@/bin/bash -s@$stub_shell -s@g" \
  "$repo/bootstrap.sh" > "$workspace/repo/bootstrap.sh"
printf 'ID=test\n' > "$workspace/os-release"
for command in age-keygen sops jq ln; do
  ln -s "$(command -v "$command")" "$workspace/tools/bin/$command"
done
export DOTFILES_AGE_KEY_REF=op://test/identity/key
export TEST_TOOLS="$workspace/tools" TEST_STATE="$workspace"
export PATH="$workspace/bin:$PATH"
write_stub() {
  {
    printf '#!%s\n' "$stub_shell"
    cat
  } > "$1"
  chmod +x "$1"
}
write_stub "$workspace/bin/uname" << 'STUB'
if [ "${1:-}" = -m ]; then echo x86_64; else echo Linux; fi
STUB
write_stub "$workspace/bin/id" << 'STUB'
if [ "$1" = -u ]; then echo 1000; else echo testuser; fi
STUB
write_stub "$workspace/bin/hostname" << 'STUB'
echo test-host
STUB
write_stub "$workspace/bin/make" << 'STUB'
touch "$TEST_STATE/make-called"
echo 'bootstrap must not depend on make' >&2
exit 97
STUB
write_stub "$workspace/bin/nix" << 'STUB'
set -euo pipefail
printf '%s\n' "$*" >> "$TEST_STATE/nix.log"
if [[ " $* " == *' shell '* ]]; then
  while [ "$1" != -c ]; do shift; done
  shift
  PATH="$TEST_TOOLS/bin:$PATH" exec "$@"
elif [[ "$*" == *'dotfiles.setup.homebrewRequired'* ]]; then
  [ "${TEST_HOMEBREW_EVAL_FAIL:-0}" = 0 ] || exit 23
  echo false
elif [[ "$*" == *'modules.secrets.prepareIdentity'* ]]; then echo "$TEST_TOOLS"
elif [[ "$*" == *'dotfiles.setup.tailscaleEnroll'* ]]; then echo "$TEST_TOOLS"
elif [[ "$*" == *'.system'* ]]; then echo "$TEST_STATE/system"
else echo 'unexpected nix invocation' >&2; exit 19
fi
STUB
write_stub "$workspace/tools/bin/op" << 'STUB'
set -euo pipefail
if [ "$1" = --version ]; then echo 'test-op'; exit 0; fi
[ "${TEST_OP_FAIL:-0}" = 0 ] || exit 17
[ "$1" != whoami ] || exit 0
[ "$1" = read ] || exit 18
while [ "$#" -gt 0 ]; do
  if [ "$1" = --out-file ]; then
    if [ "${TEST_EMPTY_KEY:-0}" = 1 ]; then : > "$2"; else cp "$TEST_IDENTITY" "$2"; fi
    case "${TEST_KEY_RACE:-}" in
      directory) mkdir "$HOME/.config/sops/age/keys.txt" ;;
      symlink) ln -s "$TEST_STATE" "$HOME/.config/sops/age/keys.txt" ;;
      file) printf 'competing identity\n' > "$HOME/.config/sops/age/keys.txt" ;;
    esac
    exit 0
  fi
  shift
done
exit 19
STUB
write_stub "$workspace/tools/bin/dotfiles-secrets-check" << 'STUB'
set -euo pipefail
key=${1:-$HOME/.config/sops/age/keys.txt}
[ -s "$key" ] || { echo 'run make bootstrap' >&2; exit 1; }
age-keygen -y "$key" >/dev/null
SOPS_AGE_KEY_FILE="$key" SOPS_GPG_EXEC=false sops --decrypt "$TEST_STATE/secret.yaml" >/dev/null
STUB
# The real package carries its tools; the double gets them from PATH.
write_stub "$workspace/tools/bin/dotfiles-identity-prepare" << 'STUB'
export PATH="$TEST_TOOLS/bin:$PATH"
exec python3 "$TEST_STATE/repo/scripts/lib/identity.py" prepare \
  "$HOME/.config/sops/age/keys.txt" "$DOTFILES_AGE_KEY_REF" \
  "$TEST_TOOLS/bin/dotfiles-secrets-check"
STUB
write_stub "$workspace/tools/bin/dotfiles-tailscale-enroll" << 'STUB'
touch "$TEST_STATE/tailscale-enrolled"
STUB
write_stub "$workspace/repo/hosts/debian/apply.sh" << 'STUB'
set -euo pipefail
printf '%s\n' "$*" >> "$TEST_STATE/debian.log"
command -v sops > /dev/null
STUB
age-keygen -o "$workspace/identity" 2> /dev/null
recipient=$(age-keygen -y "$workspace/identity")
printf 'token: synthetic-value\n' > "$workspace/plain.yaml"
sops --encrypt --age "$recipient" --input-type yaml --output-type yaml "$workspace/plain.yaml" > "$workspace/secret.yaml"
export TEST_IDENTITY="$workspace/identity"
export HOME="$workspace/home" XDG_CACHE_HOME="$workspace/cache"
mkdir -p "$HOME"
cd "$workspace/repo"
expect_failure() {
  if "$@" > "$workspace/output" 2>&1; then
    echo "unexpected success: $*" >&2
    exit 1
  fi
}
# A missing op, an empty key or a failed read never report readiness.
mv "$workspace/tools/bin/op" "$workspace/tools/bin/op.disabled"
expect_failure bash ./bootstrap.sh
[ ! -e "$HOME/.config/sops/age/keys.txt" ]
mv "$workspace/tools/bin/op.disabled" "$workspace/tools/bin/op"
export TEST_EMPTY_KEY=1
expect_failure bash ./bootstrap.sh
[ ! -e "$HOME/.config/sops/age/keys.txt" ]
export TEST_EMPTY_KEY=0
export TEST_OP_FAIL=1
expect_failure bash ./bootstrap.sh
[ ! -e "$HOME/.config/sops/age/keys.txt" ]
[ -z "$(find "$HOME" -name '.age-key.*' -print)" ]
export TEST_OP_FAIL=0
# A syntactically valid key for the wrong recipient must also fail.
age-keygen -o "$workspace/wrong-identity" 2> /dev/null
export TEST_IDENTITY="$workspace/wrong-identity"
expect_failure bash ./bootstrap.sh
[ ! -e "$HOME/.config/sops/age/keys.txt" ]
export TEST_IDENTITY="$workspace/identity"
# A competing directory, symlink or file must never become a successful restore.
for race in directory symlink file; do
  export TEST_KEY_RACE=$race
  expect_failure bash ./bootstrap.sh
  grep -q 'age key destination now exists' "$workspace/output"
  [ -z "$(find "$HOME" -name '.age-key.*' -print)" ]
  [ -z "$(find "$workspace" -maxdepth 1 -name '.age-key.*' -print)" ]
  if [ "$race" = directory ]; then
    rmdir "$HOME/.config/sops/age/keys.txt"
  else
    if [ "$race" = file ]; then
      grep -qx 'competing identity' "$HOME/.config/sops/age/keys.txt"
    fi
    rm "$HOME/.config/sops/age/keys.txt"
  fi
done
unset TEST_KEY_RACE
# A fresh machine has neither nix nor make on PATH. Only the external installer
# is replaced; the real script still verifies the download before running it.
cp bootstrap.sh "$workspace/bootstrap.saved"
mkdir -p "$workspace/cold-bin" "$workspace/cold-tmp"
cp "$workspace/bin/nix" "$workspace/nix-template"
write_stub "$workspace/installer.sh" << 'STUB'
set -eu
[ "$*" = 'install --no-confirm' ]
cp "$TEST_STATE/nix-template" "$TEST_STATE/cold-bin/nix"
touch "$TEST_STATE/nix-installed"
STUB
digest=$(sha256sum "$workspace/installer.sh" | cut -d' ' -f1)
sed -e "s/^NIX_INSTALLER_SHA256=.*/NIX_INSTALLER_SHA256=$digest/" \
  -e "s@/nix/var/nix/profiles/default@$workspace/absent-nix-profile@g" \
  "$workspace/bootstrap.saved" > bootstrap.sh
for command in bash sh dirname basename mktemp mkdir cp chmod rm cut tee touch ln python3 sha256sum uname id hostname; do
  ln -s "$(command -v "$command")" "$workspace/cold-bin/$command"
done
write_stub "$workspace/cold-bin/curl" << 'STUB'
set -eu
while [ "$#" -gt 0 ]; do
  if [ "$1" = -o ]; then cp "$TEST_STATE/installer.sh" "$2"; exit 0; fi
  shift
done
exit 1
STUB
write_stub "$workspace/cold-bin/shasum" << 'STUB'
set -eu
[ "$1" = -a ] && [ "$2" = 256 ]
sha256sum "$3"
STUB
(
  export PATH="$workspace/cold-bin" TMPDIR="$workspace/cold-tmp"
  ! command -v nix
  ! command -v make
  bash ./bootstrap.sh > "$workspace/output" 2>&1
  [ -f "$workspace/nix-installed" ]
)
cp "$workspace/bootstrap.saved" bootstrap.sh
cmp "$workspace/identity" "$HOME/.config/sops/age/keys.txt"
[ "$(stat -c %a "$HOME/.config/sops/age/keys.txt" 2> /dev/null || stat -f %Lp "$HOME/.config/sops/age/keys.txt")" = 600 ]
# Standalone Linux selects <user>-linux unless HM_USER names another profile.
grep -q 'homeConfigurations\."testuser-linux"\.config' "$workspace/nix.log"
: > "$workspace/nix.log"
HM_USER=other bash ./bootstrap.sh > "$workspace/output" 2>&1
grep -q 'homeConfigurations\."other"\.config' "$workspace/nix.log"
# Existing valid keys work even when op is unavailable; they are never replaced.
export TEST_OP_FAIL=1
bash ./bootstrap.sh > "$workspace/output" 2>&1
cmp "$workspace/identity" "$HOME/.config/sops/age/keys.txt"
export TEST_OP_FAIL=0
cp "$HOME/.config/sops/age/keys.txt" "$workspace/key.saved"
printf 'invalid\n' > "$HOME/.config/sops/age/keys.txt"
expect_failure bash ./bootstrap.sh
cp "$workspace/key.saved" "$HOME/.config/sops/age/keys.txt"
for argument in --unknown --home --check --age-key-file --help macbook-pro ''; do
  expect_failure bash ./bootstrap.sh "$argument"
done
# Debian hands identity and native packages to its backend, with tools on PATH.
printf 'ID=debian\n' > "$workspace/os-release"
bash ./bootstrap.sh > "$workspace/output" 2>&1
grep -qx bootstrap "$workspace/debian.log"
grep -q 'bootstrap-tools' "$workspace/nix.log"
printf 'ID=test\n' > "$workspace/os-release"
# Darwin, with sudo as a recording-only double unless told to execute.
write_stub "$workspace/bin/uname" << 'STUB'
if [ "${1:-}" = -m ]; then echo arm64; else echo Darwin; fi
STUB
write_stub "$workspace/bin/sudo" << 'STUB'
printf '%s\n' "$*" >> "$TEST_STATE/sudo.log"
[ "${TEST_SUDO_FAIL:-0}" = 0 ] || exit 1
if [ "${TEST_SUDO_EXECUTE:-0}" = 1 ]; then
  while [ "$#" -gt 0 ]; do
    case "$1" in
      -v) exit 0 ;;
      -H | -n) shift ;;
      *) exec "$@" ;;
    esac
  done
fi
STUB
write_stub "$workspace/bin/xcode-select" << 'STUB'
[ "$1" = -p ] && [ "${TEST_CLT_MISSING:-0}" = 0 ]
STUB
mkdir -p "$workspace/current-system/sw/bin"
write_stub "$workspace/current-system/sw/bin/darwin-rebuild" << 'STUB'
touch "$TEST_STATE/rebuilt-again"
STUB
# An activated Mac with prerequisites installed never requests sudo.
bash ./bootstrap.sh > "$workspace/output" 2>&1
[ ! -e "$workspace/sudo.log" ]
[ ! -e "$workspace/rebuilt-again" ]
cmp "$workspace/identity" "$HOME/.config/sops/age/keys.txt"
# A Mac joins the tailnet in bootstrap, once per machine (docs/adr/0005).
[ -e "$workspace/tailscale-enrolled" ]
rm "$workspace/tailscale-enrolled"
# A genuinely missing prerequisite still requires authentication before install.
export TEST_CLT_MISSING=1 TEST_SUDO_FAIL=1
expect_failure bash ./bootstrap.sh
grep -q 'administrator authentication failed' "$workspace/output"
grep -q -- '-v' "$workspace/sudo.log"
rm "$workspace/sudo.log"
export TEST_CLT_MISSING=0 TEST_SUDO_FAIL=0
# An unregistered or broken host stops before any sudo.
export TEST_HOMEBREW_EVAL_FAIL=1
expect_failure bash ./bootstrap.sh
grep -q 'register it in modules/flake/hosts.nix' "$workspace/output"
[ ! -e "$workspace/sudo.log" ]
export TEST_HOMEBREW_EVAL_FAIL=0
# The first activation restores only its own /etc backups if it fails.
mv "$workspace/current-system" "$workspace/current-system.saved"
mkdir -p "$workspace/system/sw/bin"
write_stub "$workspace/system/sw/bin/darwin-rebuild" << 'STUB'
printf '%s\n' "$*" >> "$TEST_STATE/first-activation.log"
[ "${TEST_ACTIVATION_FAIL:-0}" = 0 ] || exit 42
STUB
for file in bashrc zshrc zprofile nix/nix.custom.conf; do
  printf 'original %s\n' "$file" > "$workspace/etc/$file"
done
printf 'pre-existing backup\n' > "$workspace/etc/zprofile.before-nix-darwin"
export TEST_SUDO_EXECUTE=1 TEST_ACTIVATION_FAIL=1
expect_failure bash ./bootstrap.sh
grep -qx 'switch --flake .#test-host' "$workspace/first-activation.log"
for file in bashrc zshrc zprofile nix/nix.custom.conf; do
  grep -qx "original $file" "$workspace/etc/$file"
done
grep -qx 'pre-existing backup' "$workspace/etc/zprofile.before-nix-darwin"
for file in bashrc zshrc nix/nix.custom.conf; do
  [ ! -e "$workspace/etc/$file.before-nix-darwin" ]
done
# Existing backups can leave the rollback list empty, including on Bash 3.2.
for file in bashrc zshrc nix/nix.custom.conf; do
  cp "$workspace/etc/$file" "$workspace/etc/$file.before-nix-darwin"
done
expect_failure bash ./bootstrap.sh
! grep -q 'unbound variable' "$workspace/output"
# A successful activation retains backups instead of rolling back.
for file in bashrc zshrc zprofile nix/nix.custom.conf; do
  rm "$workspace/etc/$file.before-nix-darwin"
done
export TEST_ACTIVATION_FAIL=0
bash ./bootstrap.sh > "$workspace/output" 2>&1
for file in bashrc zshrc zprofile nix/nix.custom.conf; do
  grep -qx "original $file" "$workspace/etc/$file.before-nix-darwin"
done
[ ! -e "$workspace/make-called" ]
echo 'PASS: bootstrap without make, fresh Nix preparation, identity, Debian hand-off and first Darwin activation'
