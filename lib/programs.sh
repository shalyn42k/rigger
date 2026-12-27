# The person's own programs, taken out of a rig's units before those are stopped.
# Loaded with source, after lib/daemons.sh.
#
# A program opened from a panel's menu is born in the panel's unit (a systemd
# scope), and stopping the unit ends every process in it. So before a switch stops
# the units of the rig being left, what is the person's moves into a unit of its
# own. The program doesn't notice.
#
# Which process is whose:
#   the rig's     born with the unit, started by the autostart command itself, or
#                 the panel (programs__is_service)
#   the person's  any other one that has a window, a tray icon, a main process
#                 that has left already, or a terminal (programs__is_program)
# In doubt it is the person's: one program of the old rig too many is better than
# a closed window with unsaved text. A process with none of these signs goes down
# with the unit.

# A unit may be stopped only when all of this was read to the end and said "nobody's
# program is left". Whatever can't be asked or read is a refusal with a reason
# (PROGRAMS_WHY), never an empty list.

# Every process, by pid; for one in a unit being left, also which unit.
declare -A P_PARENT=() P_BORN=() P_NAME=() P_KIDS=() P_ON_TERMINAL=() P_UNIT=()
# When each of those units began, and what Hyprland and the tray say, by pid.
declare -A UNIT_BORN=() HAS_WINDOW=() HAS_SURFACE=() HAS_ICON=()

# Hundredths of a second a rig has to start its own programs. serpantinum's 13
# took one second. Births are counted from the boot, sleep included, as the kernel
# does for a process: a clock that is set later doesn't move them.
PROGRAMS_SETTLE="${PROGRAMS_SETTLE:-300}"
# Milliseconds the move may take.
PROGRAMS_LIMIT="${PROGRAMS_LIMIT:-2000}"
# Where the processes and the cgroups are; the tests bring their own.
PROC="${RIGGER_PROC:-/proc}"
CGROUPS="${RIGGER_CGROUPS:-/sys/fs/cgroup}"
# After a refusal: the programs that couldn't be moved, or else what went unanswered.
PROGRAMS_LEFT=""
PROGRAMS_WHY=""

# ── what there is ──────────────────────────────────────────────────────────

# Which processes have a window and which draw a panel.
programs__ask_hyprland() {
    local windows surfaces pid nobody
    PROGRAMS_WHY="Hyprland doesn't say which windows are open"
    have_session || return 1
    for _ in 1 2 3; do
        HAS_WINDOW=() HAS_SURFACE=()
        windows="$(timeout -k 0.2 1 hyprctl clients -j 2>/dev/null)" || continue
        surfaces="$(timeout -k 0.2 1 hyprctl layers -j 2>/dev/null)" || continue
        [[ "$windows" == \[* && "$surfaces" == \{* ]] || continue
        # Whose is a window without a process? X11 ones have it too, xclock included.
        nobody="$(awk -F'"' '$2 == "class" { class = $4 } $2 == "pid" && $3 !~ /^: [1-9]/ { print (class == "" ? "with no name" : class); exit }' <<< "$windows")"
        if [[ -n "$nobody" ]]; then
            nobody="${nobody:0:60}"
            PROGRAMS_WHY="Hyprland doesn't say which program the window ${nobody//[[:cntrl:]<&]/?} belongs to"
            return 1
        fi
        for pid in $(programs__pids "$windows"); do HAS_WINDOW[$pid]=1; done
        for pid in $(programs__pids "$surfaces"); do HAS_SURFACE[$pid]=1; done
        # Something is there and no process was found in it: written in another way.
        (( ${#HAS_WINDOW[@]} )) || [[ "${windows//[[:space:]]/}" == "[]" ]] || continue
        (( ${#HAS_SURFACE[@]} )) || [[ "$surfaces" != *'"namespace"'* ]] || continue
        return 0
    done
    # An old tmux keeps the name of the session it was started in.
    hyprland_lives || PROGRAMS_WHY="this terminal belongs to a Hyprland that has ended (open a new one)"
    return 1
}

# The numbers after every "pid". A window's title can't fake one: in JSON its
# quotes and line breaks are escaped.
programs__pids() { grep -oE '^ *"pid": [0-9]+' <<< "$1" | grep -oE '[0-9]+$' || true; }

programs__bus() { timeout -k 0.2 0.5 busctl --user --auto-start=no "$@" 2>/dev/null; }
programs__on_bus() { programs__bus call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus "$1" s "$2"; }

# Which processes keep a tray icon. No tray on the bus, no icons; a tray that is
# there and silent is a refusal.
programs__ask_tray() {
    HAS_ICON=()
    local tray=org.kde.StatusNotifierWatcher items item owner
    local -a names
    PROGRAMS_WHY="the tray doesn't say which programs are in it"
    owner="$(programs__on_bus NameHasOwner $tray)" || return 1
    [[ "$owner" != "b false" ]] || return 0
    items="$(programs__bus get-property $tray /StatusNotifierWatcher $tray RegisteredStatusNotifierItems)" || return 1
    # `as 2 ":1.62/StatusNotifierItem" …`: how many, then a name on the bus and a path.
    mapfile -t names < <(grep -oE '"[A-Za-z0-9_:][A-Za-z0-9_.:-]*' <<< "$items" | tr -d '"')
    [[ "$items " == "as ${#names[@]} "* ]] || return 1
    for item in "${names[@]}"; do
        if owner="$(programs__on_bus GetConnectionUnixProcessID "$item")" && [[ "$owner" =~ ^u\ ([0-9]+)$ ]]; then
            HAS_ICON[${BASH_REMATCH[1]}]=1
        else
            # Its program has just ended, or it is an unanswered question.
            [[ "$(programs__on_bus NameHasOwner "$item")" == "b false" ]] || return 1
        fi
    done
}

# Both, for a switch to ask before it changes anything.
programs_can_tell() { programs__ask_hyprland && programs__ask_tray; }

# One process, from /proc/<pid>/stat. Fails when it has ended. Read whole and with
# every number checked: the name in it is anybody's text, and bash would run a
# command it found in one of the sums.
programs__read() {
    local pid="$1" text="" name
    local -a f
    { IFS= read -r -d '' text < "$PROC/$pid/stat"; } 2>/dev/null || [[ -n "$text" ]] || return 1
    name="${text#*(}"
    # After the name: state, parent, group, session, terminal … and, 20th, the
    # start in hundredths of a second since the boot.
    read -ra f <<< "${text##*) }"
    [[ "${f[1]:-}" =~ ^[0-9]+$ && "${f[4]:-}" =~ ^-?[0-9]+$ && "${f[19]:-}" =~ ^[0-9]+$ ]] || return 1
    P_NAME[$pid]="${name%)*}"; P_PARENT[$pid]="${f[1]}"; P_BORN[$pid]="${f[19]}"
    P_KIDS[${f[1]}]+=" $pid"
    # 136 to 143 are the pseudo-terminals, what a terminal window gives.
    (( (f[4] >> 8 & 0xfff) < 136 || (f[4] >> 8 & 0xfff) > 143 )) || P_ON_TERMINAL[$pid]=1
}

# Read every process, and which of them would end with these units: those in a unit,
# and in any other that systemd stops together with it (tmux ties each pane's so).
programs__scan() {
    P_PARENT=() P_BORN=() P_NAME=() P_KIDS=() P_ON_TERMINAL=() P_UNIT=() UNIT_BORN=()
    local dir unit member shown group pids pid
    local -a members tied
    local -A seen=()
    PROGRAMS_WHY="couldn't read which programs are running"
    for dir in "$PROC"/[0-9]*/; do dir="${dir%/}"; programs__read "${dir##*/}" || true; done
    for unit in "$@"; do
        members=("$unit.scope")
        while (( ${#members[@]} )); do
            member="${members[0]}"; members=("${members[@]:1}")
            [[ -z "${seen[$member]:-}" ]] || continue
            seen[$member]=1
            shown="$(LC_ALL=C systemctl --user show -p ActiveState -p ControlGroup -p Description -p ActiveEnterTimestamp \
                -p ConsistsOf -p BoundBy -p RequiredBy -- "$member" 2>/dev/null)" || return 1
            read -ra tied <<< "$(sed -nE 's/^(ConsistsOf|BoundBy|RequiredBy)=//p' <<< "$shown" | tr '\n' ' ')"
            members+=("${tied[@]}")
            group="$(sed -n 's/^ControlGroup=//p' <<< "$shown")"
            # Ended since it was listed: there is nobody in it. Running and with no
            # place to look: not known.
            if [[ -z "$group" || ! -d "$CGROUPS$group" ]]; then
                [[ "$shown" != *ActiveState=active* ]] || return 1
                continue
            fi
            pids="$(cat "$CGROUPS$group/cgroup.procs" 2>/dev/null)" || { [[ ! -d "$CGROUPS$group" ]] || return 1; continue; }
            for pid in $pids; do
                # Born since the processes were read, or ended, as this cat has.
                [[ -n "${P_PARENT[$pid]:-}" ]] || programs__read "$pid" || { [[ ! -d "$PROC/$pid" ]] || return 1; continue; }
                P_UNIT[$pid]="$unit"
            done
            [[ "$member" != "$unit.scope" ]] || programs__unit_born "$unit" "$shown" || return 1
        done
    done
    for pid in "${!P_UNIT[@]}"; do
        # A parent as new as its child. If it has ended, the next reading knows more.
        pid="${P_PARENT[$pid]}"
        while (( pid > 1 )) && [[ -z "${P_PARENT[$pid]:-}" ]]; do
            programs__read "$pid" || return 1
            pid="${P_PARENT[$pid]}"
        done
    done
}

# When a unit began: daemons_start writes that into its description. One that an
# older rigger started has only a time of day, which a clock set since then moves;
# it is never later than its oldest process.
programs__unit_born() {
    local boot day pid
    if [[ "$2" =~ Description=rigger\ born=([0-9]+) ]]; then UNIT_BORN[$1]="${BASH_REMATCH[1]}"; return 0; fi
    boot="$(awk '/^btime [0-9]+$/ { print $2 }' "$PROC/stat")" && [[ -n "$boot" ]] || return 1
    day="$(sed -n 's/^ActiveEnterTimestamp=//p' <<< "$2")"
    # date takes an empty line for midnight.
    [[ -n "$day" ]] && day="$(date -d "$day" +%s 2>/dev/null)" || return 1
    UNIT_BORN[$1]=$(( (day - boot) * 100 ))
    for pid in "${!P_UNIT[@]}"; do
        [[ "${P_UNIT[$pid]}" != "$1" ]] || (( P_BORN[$pid] >= UNIT_BORN[$1] )) || UNIT_BORN[$1]="${P_BORN[$pid]}"
    done
}

# ── whose it is ────────────────────────────────────────────────────────────
# Each takes a pid. The case it is there for stands above it.

# fcitx5 -d, serpantinum-audio: they leave the command that started them and look
# just like a program from the menu, but they are as old as the unit.
programs__born_with() {
    (( P_BORN[$1] - UNIT_BORN[$2] <= PROGRAMS_SETTLE ))
}

# `sleep 10 && nm-applet` in the rig's autostart: late, and still the rig's. The
# parent is the very command the unit is named after.
programs__is_autostart() {
    local parent="${P_PARENT[$1]}"
    local -a args
    [[ "${P_UNIT[$parent]:-}" == "${P_UNIT[$1]}" ]] || return 1
    mapfile -d '' -t args 2>/dev/null < "$PROC/$parent/cmdline"
    [[ "${args[0]:-}" == */sh || "${args[0]:-}" == sh ]] && [[ "${args[1]:-}" == -c ]] \
        && [[ "$(daemons_unit "${args[2]:-}")" == "${P_UNIT[$1]}" ]]
}

# A panel restarted by its own update is younger than the unit.
programs__is_panel() { [[ -n "${HAS_SURFACE[$1]:-}" ]]; }

programs__is_service() {
    programs__born_with "$1" "${P_UNIT[$1]}" || programs__is_panel "$1" || programs__is_autostart "$1"
}

# Spotify: it puts its main process into a unit of its own and leaves its helpers
# in the panel's. Without them it crashes.
programs__left_behind() {
    local parent="${P_PARENT[$1]}"
    [[ -z "${P_UNIT[$parent]:-}" && -n "${P_NAME[$parent]:-}" && "${P_NAME[$parent]}" != systemd ]] \
        && ! programs__born_with "$parent" "${P_UNIT[$1]}"
}

# tmux: its server has no window, and what runs in it is on a terminal.
programs__keeps_terminal() {
    local kid
    for kid in ${P_KIDS[$1]:-}; do [[ -z "${P_ON_TERMINAL[$kid]:-}" ]] || return 0; done
    return 1
}

# A window is any program from the menu; an icon is Steam or a chat put away.
programs__is_program() {
    [[ -n "${HAS_WINDOW[$1]:-}${HAS_ICON[$1]:-}" ]] || programs__left_behind "$1" || programs__keeps_terminal "$1"
}

# ── the move ───────────────────────────────────────────────────────────────

# The first process of every program of the person's, into FOUND: from one that shows
# a sign up to the last ancestor that isn't the rig's.
FOUND=()
programs__find() {
    local pid up
    local -A first=()
    for pid in "${!P_UNIT[@]}"; do
        programs__is_program "$pid" && ! programs__is_service "$pid" || continue
        up="${P_PARENT[$pid]}"
        while [[ -n "${P_UNIT[$up]:-}" ]] && ! programs__is_service "$up"; do
            pid="$up"; up="${P_PARENT[$pid]}"
        done
        first[$pid]=1
    done
    FOUND=("${!first[@]}")
}

# This process and all under it that are still in a unit being left.
programs__tree() {
    local kid
    [[ -z "${P_UNIT[$1]:-}" ]] || echo "$1"
    for kid in ${P_KIDS[$1]:-}; do programs__tree "$kid"; done
}

# These processes into a new unit. systemd takes all of them or none, adds nothing
# to a unit that exists, and would wait 90 s for it at logout if not told.
PROGRAMS_MADE=0
programs__into_unit() {
    local unit="app-${RIGGER_UNIT_PREFIX}$1-${EPOCHSECONDS}-$(( ++PROGRAMS_MADE )).scope"
    timeout -k 0.2 1 busctl --user call org.freedesktop.systemd1 /org/freedesktop/systemd1 \
        org.freedesktop.systemd1.Manager StartTransientUnit 'ssa(sv)a(sa(sv))' "$unit" fail 3 \
        PIDs au $# "$@" TimeoutStopUSec t 10000000 CollectMode s inactive-or-failed 0 >/dev/null 2>&1
}

# Take the person's programs out of these units. Succeeds only when a whole round of
# asking and reading ended with none of them left there; else PROGRAMS_LEFT or
# PROGRAMS_WHY says what is in the way.
#
# Round after round, because a program goes on living while it is moved, and a new
# one may open. A process that ended since the reading spoils the whole list: then
# the first one goes alone, what it starts from now on is born outside, and the next
# round finds the rest.
programs_move() {
    PROGRAMS_LEFT="" PROGRAMS_WHY=""
    (( $# )) || return 0
    local -a tree
    local pid end=$(( ${EPOCHREALTIME//[.,]/} / 1000 + PROGRAMS_LIMIT ))
    while :; do
        FOUND=()
        if programs_can_tell && programs__scan "$@"; then
            PROGRAMS_WHY=""
            programs__find
            (( ${#FOUND[@]} )) || return 0
        fi
        (( ${EPOCHREALTIME//[.,]/} / 1000 < end )) || break
        for pid in "${FOUND[@]}"; do
            mapfile -t tree < <(programs__tree "$pid")
            programs__into_unit "${tree[@]}" || programs__into_unit "$pid" || true
        done
        sleep 0.01
    done
    for pid in "${FOUND[@]}"; do PROGRAMS_LEFT+="${PROGRAMS_LEFT:+, }${P_NAME[$pid]//[[:cntrl:]<&]/?}"; done
    return 1
}

# ── saying so ──────────────────────────────────────────────────────────────

# Nothing has been stopped, and the person has to learn why. With a command to go on
# with it is a switch, and the switcher shows the `refused:` line; without one the
# words are for a terminal. The notification too, but not for long: the one who would
# show it may be the very panel that hangs.
#   $1  what did not happen: the heading
#   $2  how to try again
#   $3  the command that goes on and closes them, if there is one
programs_say_refused() {
    local why="rigger can't tell which programs to keep open: $PROGRAMS_WHY. In a moment, $2"
    [[ "$PROGRAMS_WHY" != *" belongs to" ]] || why="${why/%In a moment, "$2"/Close it, then $2}"
    [[ -z "$PROGRAMS_LEFT" ]] || why="It would close $PROGRAMS_LEFT. Save your work there, close it and $2"
    if [[ -n "$3" ]]; then
        why+=". Or save your work and let rigger close programs, in a terminal: $3"
        echo "refused: ${1^}. ${why^}"
    else
        echo "rigger: $1. $why" >&2
    fi
    command -v notify-send >/dev/null && timeout -k 0.2 2 notify-send "rigger: $1" "$why" >/dev/null 2>&1 || true
}
