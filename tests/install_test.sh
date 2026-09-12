#!/usr/bin/env bash
# From nothing to a working desktop: what someone else gets when they clone this.
#
# A fresh clone, an empty HOME, `rigger install`, a login, and `rigger uninstall`.
# Everything the README promises, in the order the README promises it — because
# "works on the author's machine" is exactly the failure this project is about.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

TMP="$(mktemp -d)"
HYPR_PID=""
SCOPE=""
cleanup() {
    [[ -n "$SCOPE" ]] && systemctl --user stop "$SCOPE" 2>/dev/null
    [[ -n "$HYPR_PID" ]] && { kill "$HYPR_PID" 2>/dev/null; sleep 1; kill -9 "$HYPR_PID" 2>/dev/null; }
    rm -rf "$TMP"
}
trap cleanup EXIT

# Its own unit namespace: this test starts real systemd scopes, and a stray stop
# of "the first rigger-* unit" once killed the shell of the session it ran in.
export RIGGER_UNIT_PREFIX="rigger-test-$$-"
export HOME="$TMP/home"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_STATE_HOME="$HOME/.local/state"
mkdir -p "$HOME"

# A clone, not the working tree: this also proves the repo carries what it needs
# (the marker file every command locates the project by, for one).
git clone --quiet "$REPO" "$TMP/rigger" 2>/dev/null || { bad "git clone failed"; exit 1; }
RIGGER="$TMP/rigger/bin/rigger"
[[ -x "$RIGGER" ]] && ok "the clone has an executable rigger" || bad "bin/rigger isn't executable in a clone"

# Someone's rig: a Hyprland config, a directory to hand over, a daemon to start.
RIG="$TMP/rigs/mine"
mkdir -p "$RIG/hypr" "$RIG/kitty"
DAEMON_CMD="sh -c 'touch $TMP/daemon-ran; sleep 30'"
cat > "$RIG/hypr/hyprland.lua" <<EOF
hl.exec_cmd("$DAEMON_CMD")
hl.bind("SUPER + F13", hl.dsp.exec_cmd("true"))
EOF
echo 'font_size 12' > "$RIG/kitty/kitty.conf"

# ── first run: there is nothing to install yet ─────────────────────────────
out="$("$RIGGER" install 2>&1)"
[[ -f "$XDG_CONFIG_HOME/rigger/rigs.conf" ]] \
    && ok "install creates the registry to fill in" \
    || bad "no ~/.config/rigger/rigs.conf after the first install"
grep -qi "list your rigs\|add one" <<<"$out" \
    && ok "and says what to do next" \
    || bad "the first run doesn't say what to do: $out"

# ── declare the rig and finish ─────────────────────────────────────────────
echo "mine = $RIG" >> "$XDG_CONFIG_HOME/rigger/rigs.conf"
out="$("$RIGGER" install 2>&1)"

[[ -L "$XDG_CONFIG_HOME/hypr/hyprland.lua" ]] \
    && ok "the entry point is in place" \
    || bad "~/.config/hypr/hyprland.lua isn't a symlink to the entry point"
[[ -L "$XDG_CONFIG_HOME/kitty" && "$(readlink -f "$XDG_CONFIG_HOME/kitty")" == "$RIG/kitty" ]] \
    && ok "the rig's directories are handed over" \
    || bad "~/.config/kitty doesn't point into the rig"
[[ "$(head -1 "$XDG_STATE_HOME/rigger/active" 2>/dev/null)" == mine ]] \
    && ok "the rig is recorded as active" \
    || bad "no active rig in the state"
grep -qi "log out" <<<"$out" \
    && ok "install ends by telling you to log in again" \
    || bad "no word about logging in: $out"

"$RIGGER" doctor >/dev/null 2>&1 \
    && ok "doctor is happy with a fresh install" \
    || bad "doctor reports problems right after installing"

# ── the login ──────────────────────────────────────────────────────────────
if ! command -v Hyprland >/dev/null; then
    echo "  skip  no Hyprland — the rest needs a compositor"
    exit $failed
fi

export AQ_FORCE_BACKEND=headless HYPRLAND_NO_CRASHREPORTER=1
# Which instances exist before we start ours. Filtering by the signature of the
# session this test runs in isn't enough: the variable may not be exported here,
# and then "the other instance" resolves to the real desktop — whose binds look
# plausible enough to pass, which is exactly how this test first lied.
instances() { hyprctl instances -j 2>/dev/null | grep -o '"instance": "[^"]*"' | sed 's/.*: "//;s/"//'; }
BEFORE="$(instances)"
unset HYPRLAND_INSTANCE_SIGNATURE

Hyprland > "$TMP/hyprland.out" 2>&1 &
HYPR_PID=$!
sig=""
for _ in $(seq 1 40); do
    sleep 0.5
    sig="$(comm -13 <(printf '%s\n' "$BEFORE" | sort) <(instances | sort) | tail -1)"
    [[ -n "$sig" ]] && break
done
[[ -n "$sig" ]] || { echo "  skip  the nested instance never came up"; exit $failed; }

combos() {
    hyprctl -i "$sig" binds -j 2>/dev/null | lua -e '
        local raw = io.read("a")
        for obj in raw:gmatch("{.-}") do
            local mask = obj:match("\"modmask\":%s*(%d+)")
            local key  = obj:match("\"key\":%s*\"([^\"]*)\"")
            if mask and key and key ~= "" then print(mask .. ":" .. key) end
        end'
}
binds="$(combos)"
grep -qx "64:F13" <<<"$binds" \
    && ok "the rig's own bind works after a login" \
    || bad "the rig's bind is missing; loaded: $(tr '\n' ' ' <<<"$binds")"
grep -qx "65:D" <<<"$binds" \
    && ok "the switcher is bound" \
    || bad "no switcher after a login"

# The daemon the rig asked for has to be running, in a scope rigger can stop.
for _ in $(seq 1 20); do [[ -f "$TMP/daemon-ran" ]] && break; sleep 0.5; done
[[ -f "$TMP/daemon-ran" ]] \
    && ok "the rig's daemon was started" \
    || bad "the rig's autostart never ran"
# The unit this test's own command lands in — named, not "whichever is first".
source "$TMP/rigger/lib/daemons.sh"
SCOPE="$(daemons_unit "$DAEMON_CMD").scope"
systemctl --user is-active "$SCOPE" >/dev/null 2>&1 \
    && ok "it runs in a scope a switch can stop ($SCOPE)" \
    || bad "$SCOPE isn't running"

kill "$HYPR_PID" 2>/dev/null; sleep 1; HYPR_PID=""

# ── and back out again ─────────────────────────────────────────────────────
"$RIGGER" uninstall >/dev/null 2>&1
[[ ! -L "$XDG_CONFIG_HOME/kitty" ]] \
    && ok "uninstall takes the links back" \
    || bad "~/.config/kitty is still rigger's after uninstall"
[[ ! -e "$XDG_CONFIG_HOME/hypr/hyprland.lua" ]] \
    && ok "the entry point is gone" \
    || bad "the entry point is still installed"

exit $failed
