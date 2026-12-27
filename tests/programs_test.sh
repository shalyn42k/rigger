#!/usr/bin/env bash
# Which processes in a rig's units are the person's, and that they are moved out
# before the units are stopped (lib/programs.sh).
#
# No real process, unit or session: /proc and the cgroups are folders made here,
# and hyprctl, busctl and systemctl are fakes on PATH. "Moving" a process takes its
# number out of one file. What systemd really does is notes/, by hand, in a
# virtual machine.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export RIGGER_PROC="$TMP/proc" RIGGER_CGROUPS="$TMP/cg" RIGGER_UNIT_PREFIX="rigger-test-$$-"
export TMP HYPRLAND_INSTANCE_SIGNATURE=test
mkdir -p "$TMP/bin"
cat > "$TMP/bin/hyprctl" <<'F'
#!/usr/bin/env bash
[[ ! -e "$TMP/silent" ]] || exit 1
case "$1" in
    clients) echo "["; sed 's/.*/    "title": "a \\"pid\\": 1",\n    "pid": &,/' "$TMP/windows"; echo "]" ;;
    layers)  echo "{"; sed 's/.*/                    "pid": &/' "$TMP/surfaces"; echo "}" ;;
esac
F
cat > "$TMP/bin/busctl" <<'F'
#!/usr/bin/env bash
case "$*" in
    *RegisteredStatusNotifierItems*)
        [[ -s "$TMP/icons" ]] || exit 1
        printf 'as 1'; sed 's|.*| ":1.&/StatusNotifierItem"|' "$TMP/icons" | tr -d '\n' ;;
    *GetConnectionUnixProcessID*) n="${*: -1}"; echo "u ${n#:1.}" ;;
    *StartTransientUnit*)
        # As the real one: all of them, or none when one has ended.
        args=("$@"); for i in "${!args[@]}"; do [[ "${args[i]}" != au ]] || break; done
        count="${args[i+1]}"; pids=("${args[@]:i+2:count}")
        unit="${args[*]}"; echo "${unit#*sv)) }" >> "$TMP/moves"
        # Something ends just now, every time a whole list is asked for.
        [[ ! -e "$TMP/busy" || $count == 1 ]] || exit 1
        [[ ! -e "$TMP/refuse" ]] || exit 1
        for p in "${pids[@]}"; do [[ -d "$RIGGER_PROC/$p" ]] || exit 1; done
        for p in "${pids[@]}"; do sed -i "/^$p\$/d" "$RIGGER_CGROUPS"/*/cgroup.procs; done ;;
esac
F
cat > "$TMP/bin/systemctl" <<'F'
#!/usr/bin/env bash
u="${*: -1}"; [[ -d "$RIGGER_CGROUPS/$u" ]] || exit 0
echo "ActiveEnterTimestamp=@1000"; echo "ControlGroup=/$u"
F
chmod +x "$TMP/bin/"*
export PATH="$TMP/bin:$PATH"
for s in hyprctl busctl systemctl; do
    [[ "$(command -v "$s")" == "$TMP/bin/$s" ]] || { echo "FAIL guard: $s not stubbed"; exit 1; }
done
have_session() { [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; }
hyprland_lives() { [[ ! -e "$TMP/dead" ]]; }
# shellcheck source=/dev/null
source "$REPO/lib/daemons.sh"
# shellcheck source=/dev/null
source "$REPO/lib/programs.sh"

fail=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; fail=1; }

PANEL="$(daemons_unit "shell start")"
# A session with a panel (10) and its command (9), born with the unit at 1000.
fresh() {
    rm -rf "${TMP:?}/proc" "${TMP:?}/cg" "$TMP"/{windows,surfaces,icons,moves,silent,dead,refuse,busy}
    mkdir -p "$TMP/proc" "$TMP/cg/$PANEL.scope"
    : > "$TMP/windows"; : > "$TMP/surfaces"; : > "$TMP/icons"; : > "$TMP/moves"
    echo "btime 900" > "$TMP/proc/stat"
    proc 1 0 0 systemd; proc 2 1 0 systemd
    proc 9 1 100 bash in; proc 10 9 100 quickshell in; echo 10 > "$TMP/surfaces"
}
# proc <pid> <parent> <born, seconds after 900> <name> [in|out] [terminal]
proc() {
    mkdir -p "$TMP/proc/$1"
    echo "$1 ($4) S $2 1 1 $([[ "${6:-}" == terminal ]] && echo $((136 << 8)) || echo 0) 0 0 0 0 0 0 0 0 0 0 0 0 0 0 $(( $3 * 100 )) 0" > "$TMP/proc/$1/stat"
    : > "$TMP/proc/$1/cmdline"
    [[ "${5:-}" != in ]] || echo "$1" >> "$TMP/cg/$PANEL.scope/cgroup.procs"
}
# expect <what> <pids still in the unit>
expect() {
    local rc=0 left
    programs_move "$PANEL" || rc=$?
    left="$(sort -n "$TMP/cg/$PANEL.scope/cgroup.procs" | tr '\n' ' ')"
    [[ $rc == 0 && "$left" == "$2 " ]] && ok "$1" || bad "$1: rc $rc, left '$left', want '$2 '"
}

# ── the person's ───────────────────────────────────────────────────────────
fresh; proc 50 1 200 "my (odd) app" in; echo 50 > "$TMP/windows"
expect "a program with a window is moved, the panel stays" "9 10"
grep -q "TimeoutStopUSec t 10000000" "$TMP/moves" && grep -q "^app-$RIGGER_UNIT_PREFIX" "$TMP/moves" \
    && ok "into a unit of its own that is not one of rigger's, with a bound" || bad "unit: $(cat "$TMP/moves")"

fresh; proc 50 1 200 spotify; proc 51 50 200 zygote in; proc 52 51 201 gpu in
expect "Spotify: the helpers left in the panel's unit go too" "9 10"

fresh; proc 50 1 200 steam in; proc 51 50 200 sh in; proc 52 51 201 steamwebhelper in; echo 50 > "$TMP/icons"
expect "Steam put away to the tray: an icon is enough, with all it started" "9 10"

fresh; proc 50 1 200 steam in; proc 51 50 200 sh in; proc 52 51 201 steamwebhelper in; echo 52 > "$TMP/windows"
expect "and with a window of its helper's: its ancestors come along" "9 10"

fresh; proc 50 1 200 kitty in; proc 51 50 200 fish in terminal; proc 52 51 210 vim in terminal; echo 50 > "$TMP/windows"
expect "a terminal goes with the shell and the editor in it" "9 10"

fresh; proc 50 1 200 "tmux: server" in; proc 51 50 200 fish in terminal
expect "a tmux server: no window, but what is in it has a terminal" "9 10"

fresh; proc 50 10 200 pavucontrol in; echo 50 > "$TMP/windows"
expect "a program the panel runs as its own child" "9 10"

fresh; proc 40 10 101 serpantinum-core in; proc 50 40 200 app in; echo 50 > "$TMP/windows"
expect "a service between the panel and a program stays" "9 10 40"

fresh; proc 50 1 200 kitty in; proc 51 50 200 fish in terminal; proc 52 51 300 qs in; echo 50 > "$TMP/windows"; echo 52 >> "$TMP/surfaces"
expect "rigger menu typed into a terminal: the terminal is no panel" "9 10"

# ── the rig's ──────────────────────────────────────────────────────────────
fresh; proc 40 1 101 fcitx5 in; echo 40 > "$TMP/icons"
expect "fcitx5 -d: detached and with an icon, but as old as the unit" "9 10 40"

fresh; proc 40 1 200 wl-copy in
expect "a process with no sign at all goes down with the unit" "9 10 40"

fresh; echo 10 > "$TMP/windows"
expect "the panel's own settings window doesn't save the panel" "9 10"

fresh; proc 9 1 100 sh in; printf 'sh\0-c\0shell start\0' > "$TMP/proc/9/cmdline"; sort -un -o "$TMP/cg/$PANEL.scope/cgroup.procs"{,}
proc 40 9 110 nm-applet in; echo 40 > "$TMP/icons"
expect "sleep 10 && nm-applet in the autostart: late, and still the rig's" "9 10 40"

# The panel's own update restarted it: 10 is gone, 60 draws now, Steam is older.
fresh; rm -r "$TMP/proc/10" "$TMP/proc/9"; echo 60 > "$TMP/surfaces"
: > "$TMP/cg/$PANEL.scope/cgroup.procs"
proc 50 1 200 steam in; echo 50 > "$TMP/icons"; proc 60 1 300 quickshell in
expect "a restarted panel stays, a Steam older than it is moved" "60"

# ── while it is going on ───────────────────────────────────────────────────
fresh; proc 50 1 200 kitty in; proc 51 50 200 fish in terminal; proc 52 51 210 make in terminal; echo 50 > "$TMP/windows"; : > "$TMP/busy"
expect "make -j in a terminal: something always ends, and all is moved" "9 10"

fresh; proc 50 1 200 "evil"$'\e'"[31m" in; echo 50 > "$TMP/windows"; : > "$TMP/refuse"
PROGRAMS_LIMIT=200; rc=0; programs_move "$PANEL" || rc=$?; PROGRAMS_LIMIT=2000
[[ $rc == 1 && "$PROGRAMS_LEFT" == "evil?[31m" ]] && ok "a move that fails names the program, cleaned" || bad "refuse: $rc '$PROGRAMS_LEFT'"

fresh; proc 50 1 200 app in; echo 50 > "$TMP/windows"; : > "$TMP/silent"
rc=0; programs_move "$PANEL" || rc=$?
[[ $rc == 1 && ! -s "$TMP/moves" ]] && ok "a silent Hyprland: a failure, nothing moved" || bad "silent: $rc"
: > "$TMP/dead"
programs_ask_hyprland && ok "a dead one has no windows" || bad "dead: failed"
fresh; rc=0; programs_move || rc=$?
[[ $rc == 0 && ! -s "$TMP/moves" ]] && ok "no units: nothing to do" || bad "no units: $rc"

exit $fail
