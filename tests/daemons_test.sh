#!/usr/bin/env bash
# lib/daemons.sh — what a rig's autostart turns into, and what a switch does with it.
#
# The rules this pins down:
#   * every command from the rig's autostart runs in its own systemd scope, named
#     after the command, so it can be stopped later along with anything it spawned
#     (measured: a child detached with setsid stays in the scope's cgroup);
#   * a switch stops what the new rig doesn't ask for, starts what it does, and
#     leaves alone what both rigs share — otherwise the keyring and the polkit
#     agent would be restarted on every switch;
#   * a one-shot command (hyprctl setcursor, gsettings …) has already finished by
#     then, so its scope is gone and it simply runs again;
#   * without a session to start things into, nothing is started at all.
#
# systemctl and systemd-run are stubbed on PATH: this has to be testable on a desk
# without touching the user's real units.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

export HOME="$TMP/home"
export XDG_STATE_HOME="$HOME/.local/state"
STATE="$XDG_STATE_HOME/rigger"
mkdir -p "$STATE" "$TMP/bin"

# ── stubs ──────────────────────────────────────────────────────────────────
# "running" holds the scopes that are up; the log records every call.
: > "$TMP/running"
: > "$TMP/log"

cat > "$TMP/bin/systemctl" <<'EOF'
#!/usr/bin/env bash
echo "systemctl $*" >> "$STUB_LOG"
args=("$@")
for i in "${!args[@]}"; do
    case "${args[$i]}" in
        list-units)
            grep -v '^$' "$STUB_RUNNING" | sed 's/$/.scope loaded active running/'
            exit 0 ;;
        stop)
            unit="${args[$((i + 1))]%.scope}"
            grep -v "^${unit}$" "$STUB_RUNNING" > "$STUB_RUNNING.new" || true
            mv "$STUB_RUNNING.new" "$STUB_RUNNING"
            exit 0 ;;
    esac
done
exit 0
EOF

cat > "$TMP/bin/systemd-run" <<'EOF'
#!/usr/bin/env bash
echo "systemd-run $*" >> "$STUB_LOG"
for a in "$@"; do
    case "$a" in
        --unit=*) echo "${a#--unit=}" >> "$STUB_RUNNING" ;;
    esac
done
exit 0
EOF

chmod +x "$TMP/bin/systemctl" "$TMP/bin/systemd-run"
export STUB_LOG="$TMP/log" STUB_RUNNING="$TMP/running"
export PATH="$TMP/bin:$PATH"

# A session is what daemons are started into.
export WAYLAND_DISPLAY=wayland-test
export HYPRLAND_INSTANCE_SIGNATURE=test-instance

source "$REPO/lib/rigs.sh"
source "$REPO/lib/daemons.sh"

# systemd-run --scope stays in the foreground for the life of the command, so
# starting is backgrounded. Give the stub a moment to record the call.
settle() { sleep 0.3; }

# The autostart file is NUL-separated: a command can contain newlines.
#
# Written with printf per command rather than built in a variable: bash drops NUL
# bytes on assignment, so the commands would arrive as one glued-together string —
# which is exactly how this test first went green against a broken fixture.
write_autostart() {
    local cmd
    : > "$STATE/autostart"
    for cmd in "$@"; do printf '%s\0' "$cmd" >> "$STATE/autostart"; done
}

started_lines() { grep -c '^systemd-run ' "$TMP/log" || true; }

# ── a first login: nothing runs yet ────────────────────────────────────────
write_autostart "qs -c caelestia" "wl-paste --watch cliphist store"
daemons_sync >/dev/null 2>&1
settle

[[ "$(started_lines)" == 2 ]] \
    && ok "first login: every command is started" \
    || bad "first login: started $(started_lines) of 2"

grep -q -- "--scope" "$TMP/log" \
    && ok "commands are started in a scope" \
    || bad "systemd-run was called without --scope"

unit_a="$(daemons_unit "qs -c caelestia")"
grep -q "^${unit_a}$" "$TMP/running" \
    && ok "the scope is named after the command" \
    || bad "no scope named $unit_a is running: $(tr '\n' ' ' < "$TMP/running")"

[[ "$unit_a" == "$(daemons_unit "qs -c caelestia")" ]] \
    && ok "the same command always gets the same name" \
    || bad "the unit name isn't stable"

# ── a switch: one stays, one goes, one arrives ─────────────────────────────
: > "$TMP/log"
unit_gone="$(daemons_unit "wl-paste --watch cliphist store")"
write_autostart "qs -c caelestia" "serpantinumd start"
daemons_sync >/dev/null 2>&1
settle

grep -q "stop ${unit_gone}" "$TMP/log" \
    && ok "what the new rig doesn't ask for is stopped" \
    || bad "the old command's scope wasn't stopped: $(cat "$TMP/log")"

grep -q "unit=$(daemons_unit "serpantinumd start")" "$TMP/log" \
    && ok "what the new rig asks for is started" \
    || bad "the new command wasn't started"

grep -q "unit=${unit_a}" "$TMP/log" \
    && bad "a command both rigs share was restarted" \
    || ok "a command both rigs share is left running"

# ── a one-shot command whose scope is already gone runs again ──────────────
: > "$TMP/log"
grep -v "^${unit_a}$" "$TMP/running" > "$TMP/running.new"; mv "$TMP/running.new" "$TMP/running"
daemons_sync >/dev/null 2>&1
settle
grep -q "unit=${unit_a}" "$TMP/log" \
    && ok "a command whose scope has exited is started again" \
    || bad "a finished command wasn't restarted"

# ── no session: start nothing ──────────────────────────────────────────────
: > "$TMP/log"
if (unset WAYLAND_DISPLAY; daemons_sync >/dev/null 2>&1); then
    bad "without a session daemons_sync must fail"
else
    ok "without a session daemons_sync refuses"
fi
[[ ! -s "$TMP/log" ]] \
    && ok "without a session nothing was started" \
    || bad "something was started without a session: $(cat "$TMP/log")"

# ── stopping everything (uninstall, or a session going down) ───────────────
: > "$TMP/log"
daemons_stop_all >/dev/null 2>&1
[[ ! -s "$TMP/running" ]] \
    && ok "stop_all leaves no rigger scopes running" \
    || bad "scopes left: $(tr '\n' ' ' < "$TMP/running")"

exit $failed
