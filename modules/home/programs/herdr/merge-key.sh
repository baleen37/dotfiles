# Usage: herdr-merge-key <keys.json> <key> <action>
# Adds a global key to Herdr's keys.json unless that key, or any key for the
# same action, is already bound. Herdr writes this file itself (Settings >
# Keyboard), so it stays a plain file; a missing or invalid one is left alone.
file=$1 key=$2 action=$3
if [ ! -f "$file" ]; then
  echo "herdr: $file not found; open Herdr once, then switch again" >&2
  exit 0
fi
if ! jq -e '(.global // {}) | type == "object"' "$file" > /dev/null 2>&1; then
  echo "herdr: $file is not valid keys JSON; $key not added" >&2
  exit 0
fi
if jq -e --arg k "$key" --arg a "$action" \
  '(.global // {}) | has($k) or (to_entries | any(.value == $a))' "$file" > /dev/null; then
  exit 0
fi
trap 'rm -f "$file.tmp"' EXIT
jq --arg k "$key" --arg a "$action" '.global[$k] = $a' "$file" > "$file.tmp"
mv -f "$file.tmp" "$file"
