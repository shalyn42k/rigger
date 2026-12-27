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

# How late a process was born is measured against its unit. That takes the wall
# clock, so a clock set by more than a few seconds after login can misplace one.

# Every process, by pid; for one in a unit being left, also which unit.
declare -A P_PARENT=() P_BORN=() P_NAME=() P_KIDS=() P_ON_TERMINAL=() P_UNIT=()
# When each of those units began, and what Hyprland and the tray say, by pid.
declare -A UNIT_BORN=() HAS_WINDOW=() HAS_SURFACE=() HAS_ICON=()

# Seconds a rig has to start its own programs. serpantinum's 13 took one.
PROGRAMS_SETTLE="${PROGRAMS_SETTLE:-3}"
# Milliseconds the move may take.
PROGRAMS_LIMIT="${PROGRAMS_LIMIT:-2000}"
# Where the processes and the cgroups are; the tests bring their own.
PROC="${RIGGER_PROC:-/proc}"
CGROUPS="${RIGGER_CGROUPS:-/sys/fs/cgroup}"
# The programs the last call couldn't move, for a person to read.
PROGRAMS_LEFT=""

# ── what there is ──────────────────────────────────────────────────────────

# Which processes have a window and which draw a panel. Fails when Hyprland is
# there and doesn't answer: nothing may be stopped on a guess.
programs_ask_hyprland() {
    HAS_WINDOW=() HAS_SURFACE=()
    have_session || return 0
    local windows surfaces pid
    for _ in 1 2 3; do
        windows="$(timeout -k 0.2 1 hyprctl clients -j 2>/dev/null)" || continue
        surfaces="$(timeout -k 0.2 1 hyprctl layers -j 2>/dev/null)" || continue
        [[ "$windows" == \[* && "$surfaces" == \{* ]] || continue
        for pid in $(programs__pids "$windows"); do HAS_WINDOW[$pid]=1; done
        for pid in $(programs__pids "$surfaces"); do HAS_SURFACE[$pid]=1; done
        return 0
    done
    ! hyprland_lives
}

# The numbers after every "pid". A window's title can't fake one: in JSON its
# quotes and line breaks are escaped.
programs__pids() { grep -oE '^ *"pid": [0-9]+' <<< "$1" | grep -oE '[0-9]+$' || true; }

# Which processes keep a tray icon. No tray, no icons: never a failure.
programs__ask_tray() {
    HAS_ICON=()
    local bus=(timeout -k 0.2 0.5 busctl --user --auto-start=no) items name pid
    items="$("${bus[@]}" get-property org.kde.StatusNotifierWatcher /StatusNotifierWatcher \
        org.kde.StatusNotifierWatcher RegisteredStatusNotifierItems 2>/dev/null)" || return 0
    # An item is a name on the bus and a path: ":1.62/StatusNotifierItem".
    for name in $(grep -oE '"[A-Za-z0-9_.:-]+/' <<< "$items" | tr -d '"/'); do
        pid="$("${bus[@]}" call org.freedesktop.DBus /org/freedesktop/DBus \
            org.freedesktop.DBus GetConnectionUnixProcessID s "$name" 2>/dev/null)" || continue
        HAS_ICON[${pid#u }]=1
    done
}

# Read every process, and which of them live in these units.
programs__scan() {
    P_PARENT=() P_BORN=() P_NAME=() P_KIDS=() P_ON_TERMINAL=() P_UNIT=() UNIT_BORN=()
    local file line pid unit key value boot
    local -a f
    boot="$(awk '/^btime/ { print $2 }' "$PROC/stat")"
    for file in "$PROC"/[0-9]*/stat; do
        # Gone in the meantime: not there is an answer too.
        { read -r line < "$file"; } 2>/dev/null || continue
        pid="${line%% *}"
        P_NAME[$pid]="${line#*(}"; P_NAME[$pid]="${P_NAME[$pid]%)*}"
        # After the name, which may hold anything: state, parent, group, session,
        # terminal … and, 20th, the start in hundredths of a second since boot.
        read -ra f <<< "${line##*) }"
        P_PARENT[$pid]="${f[1]}"
        P_BORN[$pid]=$(( boot + f[19] / 100 ))
        P_KIDS[${f[1]}]+=" $pid"
        # 136 to 143 are the pseudo-terminals, what a terminal window gives.
        (( (f[4] >> 8 & 0xfff) >= 136 && (f[4] >> 8 & 0xfff) <= 143 )) && P_ON_TERMINAL[$pid]=1
    done
    for unit in "$@"; do
        while IFS='=' read -r key value; do
            case "$key" in
                ActiveEnterTimestamp) UNIT_BORN[$unit]="${value#@}" ;;
                ControlGroup)
                    for pid in $(cat "$CGROUPS$value/cgroup.procs" 2>/dev/null); do P_UNIT[$pid]="$unit"; done ;;
            esac
        done < <(systemctl --user --timestamp=unix show -p ActiveEnterTimestamp -p ControlGroup "$unit.scope" 2>/dev/null)
    done
}

# ── whose it is ────────────────────────────────────────────────────────────
# Each takes a pid. The case it is there for stands above it.

# fcitx5 -d, serpantinum-audio: they leave the command that started them and look
# just like a program from the menu, but they are as old as the unit.
programs__born_with() {
    (( ${P_BORN[$1]:-0} - ${UNIT_BORN[$2]:-0} <= PROGRAMS_SETTLE ))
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

# A panel restarted by its own update is younger than the unit. A menu typed into
# a terminal draws a surface too, and that doesn't make the terminal a panel.
programs__is_panel() {
    [[ -n "${HAS_SURFACE[$1]:-}" ]] || return 1
    local up="${P_PARENT[$1]}"
    while [[ -n "${P_UNIT[$up]:-}" ]]; do
        [[ -z "${HAS_WINDOW[$up]:-}" ]] || return 1
        up="${P_PARENT[$up]}"
    done
}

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

# The first process of every program of the person's, one pid per line: from one
# that shows a sign up to the last ancestor that isn't the rig's.
programs__find() {
    local pid up
    for pid in "${!P_UNIT[@]}"; do
        programs__is_program "$pid" && ! programs__is_service "$pid" || continue
        up="${P_PARENT[$pid]}"
        while [[ -n "${P_UNIT[$up]:-}" ]] && ! programs__is_service "$up"; do
            pid="$up"; up="${P_PARENT[$pid]}"
        done
        echo "$pid"
    done | sort -un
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

# Take the person's programs out of these units. Fails, with PROGRAMS_LEFT set,
# when Hyprland is silent or something is still there at the end.
#
# Round after round, because a program goes on living while it is moved. A process
# that ended since the reading spoils the whole list: then the first one goes
# alone, what it starts from now on is born outside, and the next round finds the
# rest.
programs_move() {
    PROGRAMS_LEFT=""
    (( $# )) && have_session || return 0
    programs_ask_hyprland || return 1
    programs__ask_tray
    local -a found tree
    local pid end=$(( ${EPOCHREALTIME//[.,]/} / 1000 + PROGRAMS_LIMIT ))
    while :; do
        programs__scan "$@"
        mapfile -t found < <(programs__find)
        (( ${#found[@]} )) || return 0
        (( ${EPOCHREALTIME//[.,]/} / 1000 < end )) || break
        for pid in "${found[@]}"; do
            mapfile -t tree < <(programs__tree "$pid")
            programs__into_unit "${tree[@]}" || programs__into_unit "$pid" || true
        done
        sleep 0.01
    done
    for pid in "${found[@]}"; do PROGRAMS_LEFT+="${PROGRAMS_LEFT:+, }${P_NAME[$pid]//[[:cntrl:]]/?}"; done
    return 1
}

# ── saying so ──────────────────────────────────────────────────────────────
# The switcher shows no reason for a failure, so it goes out as a notification:
# nothing has been stopped, and the old panel is there to show it.

programs__say() {
    echo "rigger: $1. $2" >&2
    command -v notify-send >/dev/null && notify-send "rigger: $1" "$2" || true
}

programs_say_silent() {
    programs__say "Hyprland doesn't answer" "Can't tell which windows are open. $1 Try again in a moment"
}

programs_say_left() {
    local rig
    rig="$(active_name || true)"
    if [[ -z "$PROGRAMS_LEFT" ]]; then
        programs_say_silent "The switch to $rig is half done, and nothing was closed."
        return 0
    fi
    programs__say "the switch to $rig is half done" \
        "It would close $PROGRAMS_LEFT. Save your work there, close it and choose $rig again. To let rigger close it: rigger switch $(shell_word "$rig") --close-programs"
}
