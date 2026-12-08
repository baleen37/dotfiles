#!/usr/bin/env bash
# Check that flake.nix nixConfig and modules/cache-config.nix are in sync.
# Used as a pre-commit hook.

set -euo pipefail

REPO_ROOT="$(git rev-parse --show-toplevel)"
FLAKE="$REPO_ROOT/flake.nix"
CACHE_CONFIG="$REPO_ROOT/modules/cache-config.nix"

# Extract the top-level nixConfig block once for both comparisons.
# Uses awk for BSD/GNU sed compatibility.
flake_nix_config=$(awk '
  !in_nix_config && /^[[:space:]]*nixConfig[[:space:]]*=[[:space:]]*[{][[:space:]]*$/ {
    indent = $0
    sub(/nixConfig.*/, "", indent)
    in_nix_config = 1
  }
  in_nix_config {
    print
    closing = $0
    sub(/[[:space:]]+$/, "", closing)
    if (closing == indent "};") exit
  }
' "$FLAKE")

# Extract substituters from flake.nix (within nixConfig block)
flake_substituters=$(printf '%s\n' "$flake_nix_config" \
  | awk '/substituters/,/\]/' | grep -o '"[^"]*"' | sort)

# Extract substituters from cache-config.nix
cache_substituters=$(awk '/substituters/,/\]/' "$CACHE_CONFIG" \
  | grep -o '"[^"]*"' | sort)

# Extract trusted-public-keys from flake.nix (within nixConfig block)
flake_keys=$(printf '%s\n' "$flake_nix_config" \
  | awk '/trusted-public-keys/,/\]/' | grep -o '"[^"]*"' | sort)

# Extract trusted-public-keys from cache-config.nix
cache_keys=$(awk '/trusted-public-keys/,/\]/' "$CACHE_CONFIG" \
  | grep -o '"[^"]*"' | sort)

errors=0

if [ "$flake_substituters" != "$cache_substituters" ]; then
  echo "ERROR: substituters mismatch between flake.nix and modules/cache-config.nix" >&2
  echo "" >&2
  echo "flake.nix:" >&2
  echo "$flake_substituters" >&2
  echo "" >&2
  echo "modules/cache-config.nix:" >&2
  echo "$cache_substituters" >&2
  errors=1
fi

if [ "$flake_keys" != "$cache_keys" ]; then
  echo "ERROR: trusted-public-keys mismatch between flake.nix and modules/cache-config.nix" >&2
  echo "" >&2
  echo "flake.nix:" >&2
  echo "$flake_keys" >&2
  echo "" >&2
  echo "modules/cache-config.nix:" >&2
  echo "$cache_keys" >&2
  errors=1
fi

if [ "$errors" -eq 0 ]; then
  echo "Cache config is in sync."
fi

exit $errors
