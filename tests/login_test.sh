#!/usr/bin/env bash
# What a login actually does: Hyprland finds ~/.config/hypr/hyprland.lua by itself
# and opens it — a symlink to rigger's entry point.
#
# This exists because that one detail broke a real session. Lua reports the path a
# chunk was opened BY, not where the file lives, so a directory derived from it
# pointed at ~/.config/hypr, where none of the modules next to entry.lua are; the
# dofile failed at the top level of the config and Hyprland loaded nothing at all —
# no binds, no rig, no shell. Every check before this one either loaded entry.lua
# by its real path or started Hyprland with `-c <path>`, and with an explicit -c
# the path arrives already resolved. Neither could see it.
#
# So: a real nested Hyprland, no -c, a fixture rig of our own, and stubs where a
# command would otherwise start a daemon. Skips when there's no compositor to run.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

command -v Hyprland >/dev/null || { echo "  skip  no Hyprland to start"; exit 0; }

failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

TMP="$(mktemp -d)"
HYPR_PID=""
cleanup() {
    [[ -n "$HYPR_PID" ]] && { kill "$HYPR_PID" 2>/dev/null; sleep 1; kill -9 "$HYPR_PID" 2>/dev/null; }
    rm -rf "$TMP"
}
trap cleanup EXIT

export HOME="$TMP/home"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_STATE_HOME="$HOME/.local/state"
STATE="$XDG_STATE_HOME/rigger"
mkdir -p "$STATE" "$XDG_CONFIG_HOME/rigger" "$XDG_CONFIG_HOME/hypr-shared/bin"

# A rig of our own: one module of its own, one bind, one daemon to autostart.
RIG="$TMP/rigs/probe"
mkdir -p "$RIG/hypr"
cat > "$RIG/hypr/variables.lua" <<'EOF'
return { combo = "SUPER + F13" }
EOF
cat > "$RIG/hypr/hyprland.lua" <<'EOF'
local vars = require("variables")
hl.exec_cmd("probe-daemon")
hl.bind(vars.combo, hl.dsp.exec_cmd("true"))
EOF

cat > "$XDG_CONFIG_HOME/rigger/rigs.conf" <<EOF
probe = $RIG
EOF
cat > "$XDG_CONFIG_HOME/rigger/contract.conf" <<'EOF'
launcher = SHIFT + TAB
EOF

# The shared modules are the real ones; only the commands are stubbed, so nothing
# this test runs can start a daemon on the machine it runs on.
for f in "$REPO"/.config/hypr-shared/*.lua; do
    ln -sf "$f" "$XDG_CONFIG_HOME/hypr-shared/$(basename "$f")"
done
cat > "$XDG_CONFIG_HOME/hypr-shared/bin/rigger" <<EOF
#!/usr/bin/env bash
echo "rigger \$*" >> "$TMP/calls.log"
EOF
cp "$XDG_CONFIG_HOME/hypr-shared/bin/rigger" "$XDG_CONFIG_HOME/hypr-shared/bin/rigdo"
chmod +x "$XDG_CONFIG_HOME/hypr-shared/bin/"*

# The layout rigger installs, laid out by rigger's own code.
source "$REPO/lib/rigs.sh"
source "$REPO/lib/links.sh"
printf '%s\n%s\n%s\n' probe "$RIG" "$RIG/hypr" > "$STATE/active"
links_apply probe >/dev/null 2>&1 || { bad "links_apply failed"; exit 1; }

[[ -L "$XDG_CONFIG_HOME/hypr/hyprland.lua" ]] \
    && ok "the config Hyprland will open is a symlink to the entry point" \
    || bad "~/.config/hypr/hyprland.lua isn't a symlink — this test would prove nothing"

# No -c. Hyprland finds the config itself, which is the whole point.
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
if [[ -z "$sig" ]]; then
    echo "  skip  the nested instance never came up (no seat or no backend here)"
    exit $failed
fi

# Named combos, not a count. When the config fails to load, Hyprland comes up on
# its own default config — which has binds of its own, so a count alone reads as
# success while nothing of ours is there.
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
    && ok "the rig's own bind is there" \
    || bad "the rig's bind (SUPER+F13 -> 64:F13) is missing; loaded: $(tr '\n' ' ' <<<"$binds")"

grep -qx "65:D" <<<"$binds" \
    && ok "the switcher is bound" \
    || bad "SUPER+SHIFT+D is missing — the entry point did not run"

grep -qx "1:TAB" <<<"$binds" \
    && ok "the contract from the user's config is applied" \
    || bad "SHIFT+TAB from the contract is missing"

[[ ! -s "$STATE/last-error" ]] \
    && ok "the rig loaded without an error" \
    || bad "last-error: $(head -3 "$STATE/last-error")"

grep -q "probe-daemon" "$STATE/autostart" 2>/dev/null \
    && ok "the rig's autostart was collected" \
    || bad "nothing was collected into $STATE/autostart"

grep -q "rigger login" "$TMP/calls.log" 2>/dev/null \
    && ok "the entry point handed off to rigger login" \
    || bad "rigger login was never called"

# The switch is a reload, so a reload must rebuild the set rather than stack it.
hyprctl -i "$sig" reload >/dev/null 2>&1
sleep 2
after="$(combos)"
[[ "$after" == "$binds" ]] \
    && ok "a reload rebuilds the same set ($(grep -c . <<<"$after") binds)" \
    || bad "the set changed across a reload: $(diff <(echo "$binds") <(echo "$after") | tr '\n' ' ')"

exit $failed
