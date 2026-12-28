#!/usr/bin/env bash
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_STATE_HOME="$HOME/.local/state"
export WAYLAND_DISPLAY=wayland-test
unset qsConfig
mkdir -p "$XDG_STATE_HOME/rigger" "$TMP/bin"

cat > "$TMP/bin/systemd-run" <<'EOF'
#!/usr/bin/env bash
while [[ $# -gt 0 && "$1" != "--" ]]; do shift; done
shift
exec "$@"
EOF
printf '#!/usr/bin/env bash\nexit 0\n' > "$TMP/bin/systemctl"
chmod +x "$TMP/bin/systemd-run" "$TMP/bin/systemctl"
export PATH="$TMP/bin:$PATH"

fail=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; fail=1; }

OUT="$TMP/out"
printf 'echo "[$qsConfig]" > %s' "$OUT" > "$XDG_STATE_HOME/rigger/autostart"
printf 'qsConfig=ii\0OTHER=x y' > "$XDG_STATE_HOME/rigger/env"

"$REPO/bin/rigger" daemons >/dev/null 2>&1
for _ in $(seq 1 50); do [[ -s "$OUT" ]] && break; sleep 0.1; done
[[ "$(cat "$OUT" 2>/dev/null)" == "[ii]" ]] \
    && ok "a command sees the rig's hl.env" \
    || bad "a command sees the rig's hl.env: got '$(cat "$OUT" 2>/dev/null)'"

rm -f "$OUT" "$XDG_STATE_HOME/rigger/env"
"$REPO/bin/rigger" daemons >/dev/null 2>&1
for _ in $(seq 1 50); do [[ -s "$OUT" ]] && break; sleep 0.1; done
[[ "$(cat "$OUT" 2>/dev/null)" == "[]" ]] \
    && ok "without an env file the command still runs" \
    || bad "without an env file: got '$(cat "$OUT" 2>/dev/null)'"

exit $fail
