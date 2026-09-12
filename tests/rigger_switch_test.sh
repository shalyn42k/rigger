#!/usr/bin/env bash
# bin/rigger switch — what switching a rig means, end to end.
#
# The pipeline, in order, each step printing `stage <name> ok|fail` so the overlay
# can animate real events instead of a blind timer:
#
#   preflight  every place the new rig will take is free, ours, or has a free
#              backup. Checked BEFORE anything changes: a switch that stops
#              halfway leaves a desktop assembled from two rigs.
#   links      the rig's hypr entry by entry, its other directories as a whole,
#              and the active-rig state written for the entry point to read.
#   reload     hyprctl reload — Hyprland re-runs rigger's entry point, which loads
#              the new rig. Measured on 0.56.2: a fresh lua state, binds rebuilt
#              from scratch, nothing stacked.
#   daemons    the new rig's autostart collected and reconciled with what runs.
#   hooks      the user's post-switch hook, if there is one.
#
# Everything runs in a sandbox with hyprctl, systemctl and systemd-run stubbed:
# this must be safe to run on a desk, inside a live session, without touching it.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

export HOME="$TMP/home"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_STATE_HOME="$HOME/.local/state"
export WAYLAND_DISPLAY=wayland-test
export HYPRLAND_INSTANCE_SIGNATURE=test-instance
CFG="$XDG_CONFIG_HOME"
STATE="$XDG_STATE_HOME/rigger"
RIGS="$TMP/rigs"
mkdir -p "$STATE" "$CFG/rigger" "$TMP/bin"

# ── rigs ───────────────────────────────────────────────────────────────────
mkdir -p "$RIGS/alpha/hypr" "$RIGS/alpha/kitty" "$RIGS/beta/hypr" "$RIGS/beta/fish"
echo '-- alpha' > "$RIGS/alpha/hypr/hyprland.lua"
echo '-- beta'  > "$RIGS/beta/hypr/hyprland.lua"
cat > "$CFG/rigger/rigs.conf" <<EOF
rigs = $RIGS
EOF

# ── stubs ──────────────────────────────────────────────────────────────────
: > "$TMP/log"
: > "$TMP/running"
export STUB_LOG="$TMP/log" STUB_RUNNING="$TMP/running"

cat > "$TMP/bin/hyprctl" <<'EOF'
#!/usr/bin/env bash
echo "hyprctl $*" >> "$STUB_LOG"
case "$1" in
    binds) echo "[]" ;;
    systeminfo) echo "configProvider: lua" ;;
esac
exit 0
EOF

cat > "$TMP/bin/systemctl" <<'EOF'
#!/usr/bin/env bash
echo "systemctl $*" >> "$STUB_LOG"
for a in "$@"; do
    [[ "$a" == "list-units" ]] && { grep -v '^$' "$STUB_RUNNING" | sed 's/$/.scope loaded active running/'; exit 0; }
done
exit 0
EOF

cat > "$TMP/bin/systemd-run" <<'EOF'
#!/usr/bin/env bash
echo "systemd-run $*" >> "$STUB_LOG"
for a in "$@"; do
    case "$a" in --unit=*) echo "${a#--unit=}" >> "$STUB_RUNNING" ;; esac
done
exit 0
EOF

cat > "$TMP/bin/notify-send" <<'EOF'
#!/usr/bin/env bash
echo "notify-send $*" >> "$STUB_LOG"
EOF

chmod +x "$TMP/bin"/*
export PATH="$TMP/bin:$PATH"

RIGGER="$REPO/bin/rigger"
run() { "$RIGGER" "$@" 2>&1; }

# ── a plain switch ─────────────────────────────────────────────────────────
out="$(run switch alpha)"

for stage in preflight links reload daemons; do
    grep -q "^stage $stage ok$" <<<"$out" \
        && ok "switch: stage $stage reported ok" \
        || bad "switch: no 'stage $stage ok' in the output: $(tr '\n' '|' <<<"$out")"
done

grep -q "^active: alpha$" <<<"$out" \
    && ok "switch: the last line names the active rig" \
    || bad "switch: no 'active: alpha' line"

[[ "$(head -1 "$STATE/active" 2>/dev/null)" == alpha ]] \
    && ok "switch: the active rig is written to the state" \
    || bad "switch: $STATE/active doesn't name alpha"
[[ "$(sed -n 3p "$STATE/active" 2>/dev/null)" == "$RIGS/alpha/hypr" ]] \
    && ok "switch: the state carries the rig's hypr directory" \
    || bad "switch: the state has no hypr directory"

[[ -L "$CFG/kitty" && "$(readlink -f "$CFG/kitty")" == "$RIGS/alpha/kitty" ]] \
    && ok "switch: the rig's directories are linked into ~/.config" \
    || bad "switch: ~/.config/kitty doesn't point into alpha"

[[ -L "$CFG/hypr/hyprland.lua" ]] \
    && ok "switch: rigger's entry point is in ~/.config/hypr" \
    || bad "switch: there's no entry point in ~/.config/hypr"

grep -q "^hyprctl reload" "$TMP/log" \
    && ok "switch: the compositor was asked to reload" \
    || bad "switch: no reload was requested"

grep -q "^hyprctl eval" "$TMP/log" \
    && ok "switch: the autostart is collected through the compositor" \
    || bad "switch: nothing collected the autostart after the reload"

# ── switching again: the previous rig's links go away ──────────────────────
out="$(run switch beta)"
grep -q "^active: beta$" <<<"$out" \
    && ok "switch: the second switch reports the new rig" \
    || bad "switch: the second switch didn't finish"
[[ -L "$CFG/fish" ]] \
    && ok "switch: the new rig's directories are linked" \
    || bad "switch: ~/.config/fish isn't linked"
[[ ! -e "$CFG/kitty" ]] \
    && ok "switch: the previous rig's directory is unlinked" \
    || bad "switch: ~/.config/kitty is still there after switching away"

# ── the hook runs, with the rig's name and path ────────────────────────────
mkdir -p "$CFG/rigger/hooks"
cat > "$CFG/rigger/hooks/post-switch" <<EOF
#!/usr/bin/env bash
printf '%s %s\n' "\$1" "\$2" > "$TMP/hook-ran"
EOF
chmod +x "$CFG/rigger/hooks/post-switch"

out="$(run switch alpha)"
grep -q "^stage hooks ok$" <<<"$out" \
    && ok "hook: the stage is reported" \
    || bad "hook: no 'stage hooks ok'"
[[ "$(cat "$TMP/hook-ran" 2>/dev/null)" == "alpha $RIGS/alpha" ]] \
    && ok "hook: it gets the rig's name and path" \
    || bad "hook: got '$(cat "$TMP/hook-ran" 2>/dev/null)'"

# ── preflight refuses, and nothing changes ─────────────────────────────────
rm -rf "$CFG/fish" "$CFG/fish.pre-rig"
mkdir -p "$CFG/fish" "$CFG/fish.pre-rig"
echo second > "$CFG/fish/config.fish"
echo first  > "$CFG/fish.pre-rig/config.fish"
: > "$TMP/log"

out="$(run switch beta)"
rc=$?

[[ $rc -ne 0 ]] \
    && ok "preflight: a refused switch exits non-zero" \
    || bad "preflight: the switch reported success"
grep -q "^stage preflight fail$" <<<"$out" \
    && ok "preflight: the failure is reported as a stage" \
    || bad "preflight: no 'stage preflight fail': $(tr '\n' '|' <<<"$out")"
[[ "$(head -1 "$STATE/active")" == alpha ]] \
    && ok "preflight: the active rig is unchanged" \
    || bad "preflight: the state was rewritten despite the refusal"
[[ "$(cat "$CFG/fish/config.fish")" == second ]] \
    && ok "preflight: the user's files are untouched" \
    || bad "preflight: the files changed"
grep -q "reload" "$TMP/log" \
    && bad "preflight: the compositor was reloaded despite the refusal" \
    || ok "preflight: nothing reached the compositor"

# ── an unknown rig ─────────────────────────────────────────────────────────
out="$(run switch no-such-rig)"
rc=$?
[[ $rc -ne 0 ]] \
    && ok "an unknown rig exits non-zero" \
    || bad "an unknown rig reported success"

# ── status and doctor answer without a session ─────────────────────────────
out="$(run status)"
grep -q "alpha" <<<"$out" \
    && ok "status: names the active rig" \
    || bad "status: doesn't name the active rig: $out"

out="$(run doctor)"
grep -q "alpha" <<<"$out" && grep -q "beta" <<<"$out" \
    && ok "doctor: lists the rigs it found" \
    || bad "doctor: doesn't list the rigs: $out"

exit $failed
