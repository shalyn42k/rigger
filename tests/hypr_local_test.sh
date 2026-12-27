#!/usr/bin/env bash
# The keybind map reads this machine's hypr-local after the rig, the way the
# entry point does: its binds are listed, its unbinds take keys away, and a
# mistake in it costs none of the rig's binds.
#
# Sandboxed: HOME and XDG_* point into a temp dir, exported from inside this
# script.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_STATE_HOME="$HOME/.local/state"
mkdir -p "$XDG_CONFIG_HOME/rigger/rigs/beta" "$XDG_STATE_HOME/rigger"
ln -s "$REPO/.config/hypr-shared" "$XDG_CONFIG_HOME/hypr-shared"
printf 'rigs = %s/rigs\n' "$TMP" > "$XDG_CONFIG_HOME/rigger/rigs.conf"
printf 'launcher = SUPER + M\n' > "$XDG_CONFIG_HOME/rigger/contract.conf"

failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

# alpha is a plain config; beta loads rigger's prelude and contract itself.
mkdir -p "$TMP/rigs/alpha/hypr" "$TMP/rigs/beta/hypr"
cat > "$TMP/rigs/alpha/hypr/hyprland.lua" <<'EOF_A'
hl.bind("SUPER + Q", hl.dsp.window.close())
hl.bind("SUPER+S", hl.dsp.exec_cmd("rig-s"))
hl.define_submap("resize", function()
    hl.bind("escape", hl.dsp.submap("reset"))
end)
EOF_A
cat > "$TMP/rigs/beta/hypr/hyprland.lua" <<'EOF_B'
dofile(os.getenv("HOME") .. "/.config/hypr-shared/rigbinds.lua")
__rig.begin("beta")
hl.bind("SUPER + Q", hl.dsp.window.close())
hl.bind("SUPER + S", hl.dsp.exec_cmd("rig-s"))
hl.bind("SUPER + F", hl.dsp.exec_cmd("rig-f"))
dofile(os.getenv("HOME") .. "/.config/hypr-shared/contract-binds.lua")
EOF_B
# A rule for a key only the machine's file binds: live, it does not apply.
printf 'SUPER + U = SUPER + I\nSUPER + F = SUPER + G\n' > "$XDG_CONFIG_HOME/rigger/rigs/beta/binds"

# One line per bind: keys|owner|submap|dispatcher|action
dump() {
    "$REPO/bin/rigbinds-dump" "$1" | python3 -c '
import json, sys
d = json.load(sys.stdin)
for b in d["binds"]:
    print("|".join([b["keys"], b["owner"], b.get("submap") or "",
                    b["dispatcher"] or "", b["action"] or ""]))'
}
field() {
    "$REPO/bin/rigbinds-dump" "$1" | python3 -c '
import json, sys
d = json.load(sys.stdin)
print(json.dumps(d.get(sys.argv[1], "absent")))' "$2"
}
has()   { grep -qF -- "$2" <<< "$1"; }
count() { grep -cF -- "$2" <<< "$1"; }

# ── no file ─────────────────────────────────────────────────────────────────
out="$(dump beta)"
has "$out" "SUPER + S|beta||" && ok "no file: the rig's binds as they are" || bad "no file: $out"
has "$out" "|machine|" && bad "no file: nothing belongs to the machine" || ok "no file: nothing belongs to the machine"
[[ "$(field beta localError)" == null ]] && ok "no file: localError is null" \
    || bad "no file: localError $(field beta localError)"
has "$(dump alpha)" "escape|unknown|resize|" && ok "a rig's submap binds are listed" \
    || bad "rig submap: $(dump alpha)"

# ── the machine's file ──────────────────────────────────────────────────────
mkdir -p "$XDG_CONFIG_HOME/hypr-local"
cat > "$XDG_CONFIG_HOME/hypr-local/hyprland.lua" <<'EOF_L'
hl.unbind("SUPER + S")
hl.unbind("SUPER + M")
hl.bind("SUPER + U", hl.dsp.exec_cmd("local-u"))
hl.bind("SUPER + M", hl.dsp.exec_cmd("local-m"))
hl.define_submap("gaming", function()
    hl.bind("SUPER + Q", hl.dsp.exec_cmd("local-gaming"))
end)
EOF_L

for rig in alpha beta; do
    out="$(dump "$rig")"
    has "$out" "SUPER + U|machine||exec_cmd(local-u)" && ok "$rig: a machine bind is listed as the machine's" \
        || bad "$rig: machine bind: $out"
    has "$out" "rig-s" && bad "$rig: an unbound key is still there: $out" \
        || ok "$rig: an unbound key is gone, however it was spelled"
    has "$out" "SUPER + Q|machine|gaming|" && ok "$rig: a submap bind is listed with its submap" \
        || bad "$rig: submap bind: $out"
done

out="$(dump beta)"
has "$out" "SUPER + G|beta||exec_cmd(rig-f)" && ok "the rig's own rule still applies to the rig" \
    || bad "rig rule: $out"
has "$out" "SUPER + I|" && bad "a rule must not move a machine bind: $out" \
    || ok "a rule does not move a machine bind"
# The contract loads after the machine's file and takes its combo back, once.
[[ "$(count "$out" "SUPER + SHIFT + D|")" == 1 && "$(count "$out" "SUPER + SHIFT + B|")" == 1 ]] \
    && ok "the rig's contract is not listed twice" || bad "contract twice: $out"
[[ "$(count "$out" "SUPER + M|")" == 1 ]] && has "$out" "SUPER + M|shared||" && has "$out" "|launcher" \
    && ok "the contract wins over the machine's file, as at login" || bad "contract: $out"
has "$out" "local-m" && bad "the machine's bind on a contract combo survived" \
    || ok "the machine's bind on a contract combo is gone"

list="$("$REPO/bin/kbm" list alpha)"
has "$list" "local-u" && ok "kbm list shows the machine's binds" || bad "kbm list: $list"
list="$("$REPO/bin/kbm" diff)"
has "$list" "local-gaming" && bad "kbm diff: a submap bind hides the global one: $list" \
    || ok "kbm diff compares the global binds"
warn="$("$REPO/bin/kbm" remap alpha "SUPER + Q" "SUPER + U" 2>&1)"
has "$warn" "this machine's config already holds" && ok "a move onto a machine key says whose it is" \
    || bad "remap warning: $warn"
rm -f "$XDG_CONFIG_HOME/rigger/rigs/alpha/binds"

# ── an inactive rig reads the same file, unredirected ──────────────────────
ln -sfn "$TMP/rigs/beta/hypr" "$XDG_CONFIG_HOME/hypr"
: > "$TMP/rigs/beta/hypr/own.lua"
printf 'machine-note\n' > "$XDG_CONFIG_HOME/note"
cat > "$XDG_CONFIG_HOME/hypr-local/hyprland.lua" <<'EOF_L'
local f = io.open(os.getenv("HOME") .. "/.config/hypr/own.lua")
hl.bind("SUPER + U", hl.dsp.exec_cmd(f and "saw-the-active-rig" or "redirected"))
if f then f:close() end
EOF_L
has "$(dump alpha)" "saw-the-active-rig" && ok "inactive rig: the machine's file is read as it is" \
    || bad "inactive: $(dump alpha)"
rm "$XDG_CONFIG_HOME/hypr"

# ── a broken file ──────────────────────────────────────────────────────────
printf 'hl.bind("SUPER + U", hl.dsp.exec_cmd("before"))\nerror("boom-local")\n' \
    > "$XDG_CONFIG_HOME/hypr-local/hyprland.lua"
out="$(dump beta)"
has "$out" "SUPER + S|beta||" && has "$out" "exec_cmd(before)" \
    && ok "broken file: the rig's binds stay, and what was bound before the error" \
    || bad "broken: $out"
[[ "$(field beta localError)" == *boom-local* ]] && ok "broken file: localError says why" \
    || bad "localError: $(field beta localError)"
[[ "$(field beta partial)" == null ]] && ok "broken file: the rig did not load halfway" \
    || bad "partial: $(field beta partial)"
printf 'this is not lua (\n' > "$XDG_CONFIG_HOME/hypr-local/hyprland.lua"
has "$(dump beta)" "SUPER + S|beta||" && ok "a syntax error costs no rig bind" || bad "syntax: $(dump beta)"
printf '{"binds":[]}' > "$TMP/live.json"
verify="$(env RIGGER_ROOT="$REPO" lua -e '
    package.path = os.getenv("RIGGER_ROOT") .. "/lib/?.lua;" .. package.path
    print(select(2, require("rigbinds_verify").report("beta", "")))')"
has "$verify" "machine config failed" && ok "--verify names the broken file" || bad "verify: $verify"

# `kbm set` warns about a combo in use, and says whose it is.
printf 'hl.bind("SUPER + U", hl.dsp.exec_cmd("mine"))\nhl.define_submap("s", function() hl.bind("SUPER + U", hl.dsp.exec_cmd("inside")) end)\n' > "$XDG_CONFIG_HOME/hypr-local/hyprland.lua"
hits="$(env RIGGER_ROOT="$REPO" lua -e '
    local r = os.getenv("RIGGER_ROOT")
    package.path = r .. "/lib/?.lua;" .. r .. "/.config/hypr-shared/?.lua;" .. package.path
    for _, h in ipairs(require("kbm").rig_conflicts("SUPER + U")) do print(h.who, h.dispatcher) end')"
[[ "$hits" != *inside* ]] && ok "a bind inside a submap is no conflict" || bad "submap conflict: $hits"
[[ "$(grep -c mine <<< "$hits")" == 1 && "$hits" == "this machine's config"* ]] \
    && ok "a combo of this machine's is reported once, as the machine's" || bad "conflicts: $hits"

# A bind by keycode: hyprctl leaves its "key" empty and gives the code apart.
printf 'hl.bind("code:191", hl.dsp.exec_cmd("x"))\n' > "$XDG_CONFIG_HOME/hypr-local/hyprland.lua"
verify="$(env RIGGER_ROOT="$REPO" lua -e '
    package.path = os.getenv("RIGGER_ROOT") .. "/lib/?.lua;" .. package.path
    print(select(2, require("rigbinds_verify").report("alpha",
        [==[[{"modmask": 0, "key": "", "keycode": 191}]]==])))')"
has "$verify" "live only" || has "$verify" "from code only: code:191" \
    && bad "--verify: a keycode bind: $verify" || ok "--verify matches a bind by keycode"

# A config that loads the file itself, with the line uninstall gives for it: read
# once, since the entry point's __rigger is there in this reading too.
printf 'hl.bind("SUPER + U", hl.dsp.exec_cmd("mine"))\n' > "$XDG_CONFIG_HOME/hypr-local/hyprland.lua"
cp "$TMP/rigs/alpha/hypr/hyprland.lua" "$TMP/alpha.lua"
echo 'if not __rigger and not __hypr_local then __hypr_local = true; dofile((os.getenv("XDG_CONFIG_HOME") or os.getenv("HOME") .. "/.config") .. "/hypr-local/hyprland.lua") end' >> "$TMP/rigs/alpha/hypr/hyprland.lua"
[[ "$(dump alpha | grep -c mine)" == 1 ]] && ok "a config with uninstall's line: each key once" || bad "twice: $(dump alpha)"
cp "$TMP/alpha.lua" "$TMP/rigs/alpha/hypr/hyprland.lua"

exit $failed
