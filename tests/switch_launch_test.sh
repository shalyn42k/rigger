#!/usr/bin/env bash
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

QML="$REPO/src/switch/shell.qml"
block="$(sed -n '/switch-launch-script: begin/,/switch-launch-script: end/p' "$QML")"
line="$(printf '%s\n' "$block" | grep 'switchLaunchScript:')"
script="$(printf '%s\n' "$line" | sed -n "s/^[^']*switchLaunchScript: '\(.*\)'[[:space:]]*\$/\1/p")"
if [ -z "$block" ] || [ -z "$line" ] || [ -z "$script" ]; then
    echo "  FAIL launch script not found between the markers in src/switch/shell.qml"
    exit 1
fi
ok "launch script extracted"

SANDBOX="$TMP/sandbox"
RUNTIME="$SANDBOX/runtime"
mkdir -p "$RUNTIME"
cd "$SANDBOX" || exit 1

FAKE="$SANDBOX/fake-rigger"
cat > "$FAKE" <<'FAKE_EOF'
#!/bin/sh
printf '%s\n' "$@" > "$(dirname "$0")/argv"
echo "active: $2"
FAKE_EOF
chmod +x "$FAKE"

: > "$RUNTIME/rigswitch-old.log"
: > "$RUNTIME/keep.log"

n=0
while IFS= read -r name; do
    n=$((n + 1))
    rm -f "$SANDBOX/argv"
    log="$RUNTIME/rigswitch-$name-$n.log"
    sh -c "$script" sh "$RUNTIME" "$log" "$FAKE" "$name"
    label="name: $name"
    expected="$(printf 'switch\n%s' "$name")"
    got="$(cat "$SANDBOX/argv" 2>/dev/null)"
    [ "$got" = "$expected" ] && ok "argv byte for byte ($label)" || bad "argv differs ($label): got '$got'"
    [ "$(cat "$log" 2>/dev/null)" = "active: $name" ] && ok "log holds active line ($label)" || bad "log wrong ($label)"
    if find "$TMP" -name 'PWNED*' | grep -q .; then bad "a command ran ($label)"; else ok "nothing executed ($label)"; fi
done <<'NAMES'
plain
with space
Bob's rig
a;touch PWNED
$(touch PWNED)
`touch PWNED`
"dq"
NAMES

[ ! -e "$RUNTIME/rigswitch-old.log" ] && ok "old log removed" || bad "old log still there"
[ -e "$RUNTIME/keep.log" ] && ok "unrelated log kept" || bad "unrelated log removed"

[ "$failed" -eq 0 ] && echo "switch launch: all ok" || echo "switch launch: FAILED"
exit "$failed"
