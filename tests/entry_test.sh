#!/usr/bin/env bash
# .config/hypr-shared/entry.lua — the file Hyprland runs, which loads the rig.
#
# What it has to do, in order:
#   * bring up the bind ownership registry;
#   * intercept autostart — both hl.on("hyprland.start") and a bare hl.exec_cmd
#     at the top level of a rig's config. Measured on Hyprland 0.56.2: a reload
#     re-runs the whole config, so an un-intercepted exec starts a second copy of
#     every daemon on every switch;
#   * load the active rig's own hyprland.lua, whatever directory it lives in;
#   * bind the switcher and the contract LAST, so they're there even when the rig
#     failed to load — the way back must not depend on the rig.
#
# Run in a sandbox: HOME and the state directory are temporary, and `hl` is the
# stub, so nothing here touches a live session.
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
STATE="$XDG_STATE_HOME/rigger"
mkdir -p "$STATE" "$XDG_CONFIG_HOME"

RIG="$TMP/rigs/alpha"
mkdir -p "$RIG/hypr"
# A module next to the rig's config. Rigs write require("variables") and expect it
# to resolve there — which it does when Hyprland loads the rig's file, and doesn't
# when it loads rigger's. Caught on the author's caelestia, which dies on exactly
# this line if the entry point doesn't put the rig's directory on the path.
cat > "$RIG/hypr/variables.lua" <<'EOF'
return { combo = "SUPER + O" }
EOF
cat > "$RIG/hypr/hyprland.lua" <<'EOF'
-- A rig that starts a daemon at the top level and another one from the start
-- event, binds one key of its own, and requires a module of its own.
local vars = require("variables")
hl.exec_cmd("toplevel-daemon")

hl.on("hyprland.start", function()
    hl.exec_cmd("rig-shell -d")
end)

hl.bind(vars.combo, hl.dsp.exec_cmd("rig-pip"))
EOF

BROKEN="$TMP/rigs/broken"
mkdir -p "$BROKEN/hypr"
cat > "$BROKEN/hypr/hyprland.lua" <<'EOF'
hl.bind("SUPER + O", hl.dsp.exec_cmd("rig-pip"))
error("keybinds.lua: attempt to index a nil value")
EOF

# The contract data the entry point loads last.
mkdir -p "$XDG_CONFIG_HOME/rigger"
cat > "$XDG_CONFIG_HOME/rigger/contract.conf" <<'EOF'
launcher = SHIFT + TAB
EOF

# name / path / hypr — what the switch writes when it picks a rig.
write_active() {
    printf '%s\n%s\n%s\n' "$1" "$2" "$2/hypr" > "$STATE/active"
}

# Load the entry point under the stub and print facts about the result.
run_entry() {
    (cd "$REPO/lib" && lua -e '
        package.path = "./?.lua;" .. package.path
        local hl_stub = require("hl_stub")
        local hl, live, _, calls = hl_stub.new()
        _G.hl = hl
        _G.__rig = nil

        local ok, err = pcall(dofile, os.getenv("ENTRY"))

        local owners = {}
        for _, b in ipairs(live) do
            local owner = "unknown"
            if _G.__rig and _G.__rig.owner_of then
                owner = _G.__rig.owner_of(b.handle) or "unknown"
            end
            owners[#owners + 1] = b.keys .. "=" .. owner
            print("BIND " .. b.keys .. " owner=" .. owner)
        end
        print("ENTRY_OK " .. tostring(ok))
        if not ok then print("ENTRY_ERR " .. tostring(err)) end
        print("EXEC_REACHED_COMPOSITOR " .. #calls.exec)
        for _, e in ipairs(calls.exec) do print("EXEC " .. e) end
        print("SUBSCRIBED " .. #calls.on)
        for _, s in ipairs(calls.on) do print("ON " .. s.event) end

        -- The start event is what fires the collection in a live session.
        if _G.__rigger and _G.__rigger.collect then
            local list = _G.__rigger.collect()
            print("COLLECTED " .. #list)
            for _, c in ipairs(list) do print("AUTOSTART " .. c) end
        else
            print("COLLECTED none")
        end
    ')
}

export ENTRY="$REPO/.config/hypr-shared/entry.lua"

# ── a healthy rig ──────────────────────────────────────────────────────────
write_active alpha "$RIG"
out="$(run_entry 2>&1)"

grep -q "^ENTRY_OK true$" <<<"$out" \
    && ok "the entry point loads without error" \
    || { bad "the entry point failed"; sed 's/^/       /' <<<"$out" | head -10; }

grep -q "^BIND SUPER + O owner=alpha$" <<<"$out" \
    && ok "the rig's bind is attributed to the rig" \
    || bad "the rig's bind isn't owned by the rig: $(grep '^BIND' <<<"$out" | tr '\n' ' ')"

# The combo came from the rig's own module, so this bind existing at all proves
# require() resolved next to the rig's config.
grep -q "^BIND SUPER + O owner=alpha$" <<<"$out" \
    && ok "the rig's own modules resolve with require()" \
    || bad "require() didn't find the rig's module: $(grep '^ENTRY_ERR' <<<"$out")"

grep -q "^BIND SUPER + SHIFT + D owner=shared$" <<<"$out" \
    && ok "the switcher is bound and owned by shared" \
    || bad "the switcher bind is missing"

grep -q "^BIND SHIFT + TAB owner=shared$" <<<"$out" \
    && ok "the contract from the user's config is applied" \
    || bad "the contract action isn't bound"

grep -q "^EXEC_REACHED_COMPOSITOR 0$" <<<"$out" \
    && ok "no autostart command reached the compositor" \
    || bad "a command was started directly: $(grep '^EXEC ' <<<"$out" | tr '\n' ' ')"

grep -q "^AUTOSTART toplevel-daemon$" <<<"$out" \
    && ok "a top-level exec_cmd is collected" \
    || bad "the top-level command wasn't collected"

grep -q "^AUTOSTART rig-shell -d$" <<<"$out" \
    && ok "an exec_cmd from the start event is collected" \
    || bad "the start-event command wasn't collected"

[[ "$(grep -c '^ON ' <<<"$out")" == 1 ]] \
    && ok "exactly one subscription reaches Hyprland — rigger's own" \
    || bad "subscriptions reaching Hyprland: $(grep '^ON ' <<<"$out" | tr '\n' ' ')"

# ── a rig that fails to load ───────────────────────────────────────────────
write_active broken "$BROKEN"
out="$(run_entry 2>&1)"

grep -q "^ENTRY_OK true$" <<<"$out" \
    && ok "a broken rig doesn't take the entry point down with it" \
    || bad "the entry point died with the rig"

grep -q "^BIND SUPER + SHIFT + D owner=shared$" <<<"$out" \
    && ok "the switcher is bound even when the rig failed" \
    || bad "a broken rig left the session without the switcher"

[[ -s "$STATE/last-error" ]] \
    && ok "the error is recorded in the state directory" \
    || bad "nothing was written to $STATE/last-error"

# ── no active rig at all ───────────────────────────────────────────────────
rm -f "$STATE/active"
out="$(run_entry 2>&1)"

grep -q "^ENTRY_OK true$" <<<"$out" \
    && ok "no active rig is a state, not a crash" \
    || bad "the entry point failed without an active rig"

grep -q "^BIND SUPER + SHIFT + D owner=shared$" <<<"$out" \
    && ok "the switcher is bound with no rig selected" \
    || bad "with no rig there's no switcher either"

# ── loaded the way Hyprland loads it, through a symlink ────────────────────
#
# Hyprland opens ~/.config/hypr/hyprland.lua, which is a symlink to this file.
# Lua reports the path a chunk was opened by, not where the file really is, so
# a directory derived from it points at ~/.config/hypr — where none of the
# modules next to entry.lua are. Every case above loads entry.lua by its real
# path and can never see that.
mkdir -p "$XDG_CONFIG_HOME/hypr"
ln -sfn "$REPO/.config/hypr-shared/entry.lua" "$XDG_CONFIG_HOME/hypr/hyprland.lua"
export ENTRY="$XDG_CONFIG_HOME/hypr/hyprland.lua"
write_active alpha "$RIG"
out="$(run_entry 2>&1)"

grep -q "^ENTRY_OK true$" <<<"$out" \
    && ok "the entry point loads through the symlink Hyprland opens" \
    || { bad "the entry point failed when loaded through its symlink"; sed 's/^/       /' <<<"$out" | head -6; }

grep -q "^BIND SUPER + O owner=alpha$" <<<"$out" \
    && ok "the rig still loads when the entry point came through the symlink" \
    || bad "the rig didn't load through the symlink"

grep -q "^BIND SUPER + SHIFT + D owner=shared$" <<<"$out" \
    && ok "the switcher is bound when loaded through the symlink" \
    || bad "the switcher bind is missing when loaded through the symlink"


# ── a broken module of rigger's own ────────────────────────────────────────
#
# A config that fails at the top level doesn't leave you with a broken rig — it
# leaves you with no config: Hyprland falls back to its own defaults, and the
# desktop comes up with none of your keys and none of your shell. That is what a
# missing module did on 2026-09-12. Whatever else breaks, the way out has to stay.
break_module() {
    local which="$1"
    local dir="$TMP/shared-$which"
    rm -rf "$dir"
    cp -rL "$REPO/.config/hypr-shared" "$dir"
    echo 'error("deliberately broken for the test")' > "$dir/$which"
    echo "$dir/entry.lua"
}

write_active alpha "$RIG"

export ENTRY="$(break_module rigbinds.lua)"
out="$(run_entry 2>&1)"
grep -q "^ENTRY_OK true$" <<<"$out" \
    && ok "a broken registry doesn't take the config down" \
    || bad "a broken rigbinds.lua killed the entry point"
grep -q "^BIND SUPER + SHIFT + D" <<<"$out" \
    && ok "the switcher survives a broken registry" \
    || bad "no switcher bind with a broken rigbinds.lua"

export ENTRY="$(break_module contract-binds.lua)"
out="$(run_entry 2>&1)"
grep -q "^ENTRY_OK true$" <<<"$out" \
    && ok "a broken contract module doesn't take the config down" \
    || bad "a broken contract-binds.lua killed the entry point"
grep -q "^BIND SUPER + SHIFT + D" <<<"$out" \
    && ok "the switcher is bound by hand when the contract module fails" \
    || bad "no way out when contract-binds.lua fails"
grep -q "^BIND SUPER + SHIFT + B" <<<"$out" \
    && ok "so is the reference" \
    || bad "the reference bind is missing too"

exit $failed
