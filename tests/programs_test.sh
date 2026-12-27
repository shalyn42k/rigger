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
    clients) [[ ! -e "$TMP/oneline" ]] || { echo '[{"class": "app", "pid": 50}]'; exit 0; }
        echo "["; [[ ! -e "$TMP/nobody" ]] || printf '    "class": "odd<app>",\n    "title": "x",\n    "pid": %s,\n' "$(cat "$TMP/nobody")"; sed 's/.*/    "title": "a \\"pid\\": 1",\n    "pid": &,/' "$TMP/windows"; echo "]" ;;
    layers)  [[ ! -e "$TMP/oneline-layers" ]] || { echo '{"m": {"levels": {"2": [{"namespace": "bar", "pid": 40}]}}}'; exit 0; }
        echo "{"; sed 's/.*/                    "pid": &/' "$TMP/surfaces"; echo "}" ;;
esac
F
cat > "$TMP/bin/busctl" <<'F'
#!/usr/bin/env bash
case "$*" in
    *NameHasOwner*org.kde*) [[ ! -e "$TMP/no-tray" ]] && echo "b true" || echo "b false" ;;
    *NameHasOwner*) [[ -e "$TMP/mute-item" ]] && echo "b true" || echo "b false" ;;
    *RegisteredStatusNotifierItems*)
        [[ ! -e "$TMP/mute-tray" ]] || exit 1
        [[ ! -e "$TMP/odd-tray" ]] || { echo 'as 1 "/org/ayatana/item"'; exit 0; }
        printf 'as %s' "$(wc -l < "$TMP/icons")"; sed 's|.*| ":1.&/StatusNotifierItem"|' "$TMP/icons" | tr -d '\n' ;;
    *GetConnectionUnixProcessID*) [[ ! -e "$TMP/mute-item" && ! -e "$TMP/gone-item" ]] || exit 1; n="${*: -1}"; echo "u ${n#:1.}" ;;
    *StartTransientUnit*)
        # As the real one: all of them, or none when one has ended.
        args=("$@"); for i in "${!args[@]}"; do [[ "${args[i]}" != au ]] || break; done
        count="${args[i+1]}"; pids=("${args[@]:i+2:count}")
        unit="${args[*]}"; unit="${unit#*sv)) }"
        # A name that is taken is refused, also by a try that failed.
        if cut -d' ' -f1 "$TMP/moves" | grep -qxF "${unit%% *}"; then echo "${unit%% *}" >> "$TMP/taken"; exit 1; fi
        echo "$unit" >> "$TMP/moves"
        # Something ends just now, every time a whole list is asked for.
        [[ ! -e "$TMP/busy" || $count == 1 ]] || exit 1
        [[ ! -e "$TMP/refuse" ]] || exit 1
        for p in "${pids[@]}"; do [[ -d "$RIGGER_PROC/$p" ]] || exit 1; done
        for p in "${pids[@]}"; do sed -i "/^$p\$/d" "$RIGGER_CGROUPS"/*/cgroup.procs; done ;;
esac
F
cat > "$TMP/bin/systemctl" <<'F'
#!/usr/bin/env bash
[[ ! -e "$TMP/mute-systemd" ]] || exit 1
u="${*: -1}"; [[ -d "$RIGGER_CGROUPS/$u" ]] || exit 0
echo ActiveState=active; echo "ControlGroup=/$u"
[[ "$u" != *"$RIGGER_UNIT_PREFIX"* || ! -e "$TMP/tied" ]] || echo "ConsistsOf=$(cat "$TMP/tied")"
# An older rigger's unit has no mark, only the time of day (1000 is 100 after the boot).
if [[ -e "$TMP/unmarked" ]]; then
    echo "Description=[systemd-run] sh -c x"; echo "ActiveEnterTimestamp=$(LC_ALL=C date -d "@$(cat "$TMP/unmarked")" "+%a %Y-%m-%d %H:%M:%S %Z")"
else echo "Description=rigger born=10000: x"; fi
# Something is born after the processes were read.
if [[ -e "$TMP/late" ]]; then mv "$TMP/late" "$RIGGER_PROC/70"; fi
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
    rm -rf "${TMP:?}/proc" "${TMP:?}/cg" "$TMP"/{windows,surfaces,icons,moves,silent,dead,refuse,busy,taken,no-tray,mute-tray,odd-tray,mute-item,gone-item,mute-systemd,unmarked,late,tied,nobody,oneline,oneline-layers}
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
    [[ $rc == 0 && "$left" == "$2 " && ! -e "$TMP/taken" ]] && ok "$1" || bad "$1: rc $rc, left '$left', want '$2 '"
}

# refused <what> <reason>: nothing is moved, and it says why
refused() {
    local rc=0
    PROGRAMS_LIMIT=100; programs_move "$PANEL" || rc=$?; PROGRAMS_LIMIT=2000
    [[ $rc == 1 && ! -s "$TMP/moves" && -z "$PROGRAMS_LEFT" && "$PROGRAMS_WHY" == *"$2"* ]] && ok "$1" || bad "$1: rc $rc, left '$PROGRAMS_LEFT', why '$PROGRAMS_WHY', moves $(cat "$TMP/moves")"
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

# tmux ties the unit of each pane to the unit it was started in: systemd stops them
# together.
fresh; proc 50 1 200 "tmux: server" in; proc 51 50 200 fish out terminal; proc 52 51 210 vim out terminal
echo "tmux-spawn-1.scope" > "$TMP/tied"; mkdir "$TMP/cg/tmux-spawn-1.scope"; printf '51\n52\n' > "$TMP/cg/tmux-spawn-1.scope/cgroup.procs"
expect "tmux: the panel's unit is left to the panel" "9 10"
[[ ! -s "$TMP/cg/tmux-spawn-1.scope/cgroup.procs" ]] && ok "and a pane is moved out of the unit that would stop with it" || bad "pane left: $(cat "$TMP/cg/tmux-spawn-1.scope/cgroup.procs")"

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

fresh; proc 50 1 200 "a<b>&c" in; echo 50 > "$TMP/windows"; : > "$TMP/refuse"
PROGRAMS_LIMIT=50; programs_move "$PANEL"; PROGRAMS_LIMIT=2000
[[ "$PROGRAMS_LEFT" == "a?b>?c" ]] && ok "and has no markup for the notification" || bad "markup: '$PROGRAMS_LEFT'"

# cat, make -j, a panel that starts something all the time: in the unit's list, and
# not among the processes that were read a moment before.
fresh; proc 50 1 200 app in; echo 50 > "$TMP/windows"; echo 71 >> "$TMP/cg/$PANEL.scope/cgroup.procs"
expect "a pid that has ended since doesn't cut the list short" "9 10 71"

fresh; proc 70 1 200 app in; echo 70 > "$TMP/windows"; mv "$TMP/proc/70" "$TMP/late"
expect "a program born after the reading is read, and moved" "9 10"

fresh; proc 50 1 200 app in; echo 50 > "$TMP/windows"; mkdir "$TMP/proc/71"; echo 71 >> "$TMP/cg/$PANEL.scope/cgroup.procs"
refused "a process that is there and can't be read" "couldn't read"

fresh; proc 50 71 200 app in; echo 50 > "$TMP/windows"
refused "a parent nobody knows" "couldn't read"

# The name of a process is anybody's text: a line break, a bracket and a command.
fresh; proc 50 1 200 app in; echo 50 > "$TMP/windows"
printf '50 (x) 0 a[$(touch %s/ran)] 1 1 b[$(touch %s/ran)]\nq) S 1 1 1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 20000 0\n' "$TMP" "$TMP" > "$TMP/proc/50/stat"
expect "a name with a line break in it is only a name" "9 10"
[[ ! -e "$TMP/ran" ]] && ok "and no command from it is run" || bad "the name was run"

# Another unit, that the next rig wants too, is not looked at.
fresh; proc 50 1 200 app in; echo 50 > "$TMP/windows"; mkdir "$TMP/cg/shared.scope"; proc 60 1 101 applet; echo 60 > "$TMP/cg/shared.scope/cgroup.procs"; echo 60 > "$TMP/icons"
expect "a unit both rigs share is left alone" "9 10"
[[ "$(cat "$TMP/cg/shared.scope/cgroup.procs")" == 60 ]] && ok "with its service in it" || bad "shared: $(cat "$TMP/cg/shared.scope/cgroup.procs")"

# ── when a unit began ──────────────────────────────────────────────────────
fresh; echo 1000 > "$TMP/unmarked"; proc 50 1 200 app in; echo 50 > "$TMP/windows"; proc 40 1 101 fcitx5 in; echo 40 > "$TMP/icons"
expect "an older rigger's unit: by its time of day" "9 10 40"
fresh; echo 5000 > "$TMP/unmarked"; proc 50 1 200 app in; echo 50 > "$TMP/windows"
expect "and with the clock set back since: by its oldest process" "9 10"

# ── what isn't known is not empty ──────────────────────────────────────────
app() { fresh; proc 50 1 200 app in; echo 50 > "$TMP/windows"; }
app; : > "$TMP/silent"; refused "a silent Hyprland" "Hyprland doesn't say"
: > "$TMP/dead"; refused "a terminal of a session that has ended" "has ended"
app; HYPRLAND_INSTANCE_SIGNATURE="" refused "no session to ask" "Hyprland doesn't say"
app; echo -1 > "$TMP/nobody"; refused "a window with no process told: it is named" "odd?app> belongs"
app; echo 0 > "$TMP/nobody"; refused "and one that says 0" "odd?app> belongs"
app; : > "$TMP/oneline"; refused "windows written in a way it can't read" "Hyprland doesn't say"
app; : > "$TMP/oneline-layers"; refused "and panels" "Hyprland doesn't say"
app; : > "$TMP/unmarked"; refused "a unit that doesn't say when it began" "couldn't read"; rm -f "$TMP/unmarked"
app; : > "$TMP/mute-tray"; refused "a tray that is there and silent" "tray"
app; echo 50 > "$TMP/icons"; : > "$TMP/mute-item"; refused "an icon whose program isn't told" "tray"
app; : > "$TMP/odd-tray"; refused "a tray that says something strange" "tray"
app; : > "$TMP/mute-systemd"; refused "a silent systemd" "couldn't read"
app; echo 50 > "$TMP/icons"; : > "$TMP/gone-item"; expect "an icon whose program has just ended is none" "9 10"
app; : > "$TMP/no-tray"; expect "no tray at all, no icons" "9 10"
fresh; rc=0; programs_move || rc=$?
[[ $rc == 0 && ! -s "$TMP/moves" ]] && ok "no units: nothing to do" || bad "no units: $rc"

exit $fail
