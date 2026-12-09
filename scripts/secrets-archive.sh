#!/usr/bin/env bash
# Legacy plaintext SSH/GPG archive. Keep backup.tar.gz outside shared storage.
#
# Usage: scripts/secrets-archive.sh backup|restore
set -euo pipefail

case "${1:-}" in
  backup)
    umask 077
    tar -czf backup.tar.gz -C "$HOME" \
      --exclude='.gnupg/.#*' --exclude='.gnupg/S.*' --exclude='.gnupg/*.conf' \
      --exclude='.ssh/environment' .ssh/ .gnupg
    ;;
  restore)
    test -f backup.tar.gz || {
      echo 'backup.tar.gz not found' >&2
      exit 1
    }
    mkdir -p "$HOME/.ssh" "$HOME/.gnupg"
    tar -xzf backup.tar.gz -C "$HOME"
    chmod 700 "$HOME/.ssh" "$HOME/.gnupg"
    find "$HOME/.ssh" "$HOME/.gnupg" -type f -exec chmod 600 {} +
    find "$HOME/.ssh" "$HOME/.gnupg" -type d -exec chmod 700 {} +
    ;;
  *)
    echo 'usage: scripts/secrets-archive.sh backup|restore' >&2
    exit 2
    ;;
esac
