
declare -A P_PARENT=() P_BORN=() P_NAME=() P_KIDS=() P_ON_TERMINAL=() P_UNIT=()
declare -A UNIT_BORN=() HAS_WINDOW=() HAS_SURFACE=() HAS_ICON=()

PROGRAMS_SETTLE="${PROGRAMS_SETTLE:-300}"
PROGRAMS_LIMIT="${PROGRAMS_LIMIT:-2000}"
PROC="${RIGGER_PROC:-/proc}"
CGROUPS="${RIGGER_CGROUPS:-/sys/fs/cgroup}"
PROGRAMS_LEFT=""
PROGRAMS_WHY=""

programs__ask_hyprland() {
    local windows surfaces pid nobody
    PROGRAMS_WHY="Hyprland doesn't say which windows are open"
    have_session || return 1
    for _ in 1 2 3; do
        HAS_WINDOW=() HAS_SURFACE=()
        windows="$(timeout -k 0.2 1 hyprctl clients -j 2>/dev/null)" || continue
        surfaces="$(timeout -k 0.2 1 hyprctl layers -j 2>/dev/null)" || continue
        [[ "$windows" == \[* && "$surfaces" == \{* ]] || continue
        nobody="$(awk -F'"' '$2 == "class" { class = $4 } $2 == "pid" && $3 !~ /^: [1-9]/ { print (class == "" ? "with no name" : class); exit }' <<< "$windows")"
        if [[ -n "$nobody" ]]; then
            nobody="${nobody:0:60}"
            PROGRAMS_WHY="Hyprland doesn't say which program the window ${nobody//[[:cntrl:]<&]/?} belongs to"
            return 1
        fi
        for pid in $(programs__pids "$windows"); do HAS_WINDOW[$pid]=1; done
        for pid in $(programs__pids "$surfaces"); do HAS_SURFACE[$pid]=1; done
        (( ${#HAS_WINDOW[@]} )) || [[ "${windows//[[:space:]]/}" == "[]" ]] || continue
        (( ${#HAS_SURFACE[@]} )) || [[ "$surfaces" != *'"namespace"'* ]] || continue
        return 0
    done
    hyprland_lives || PROGRAMS_WHY="this terminal belongs to a Hyprland that has ended (open a new one)"
    return 1
}

programs__pids() { grep -oE '^ *"pid": [0-9]+' <<< "$1" | grep -oE '[0-9]+$' || true; }

programs__bus() { timeout -k 0.2 0.5 busctl --user --auto-start=no "$@" 2>/dev/null; }
programs__on_bus() { programs__bus call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus "$1" s "$2"; }

programs__ask_tray() {
    HAS_ICON=()
    local tray=org.kde.StatusNotifierWatcher items item owner
    local -a names
    PROGRAMS_WHY="the tray doesn't say which programs are in it"
    owner="$(programs__on_bus NameHasOwner $tray)" || return 1
    [[ "$owner" != "b false" ]] || return 0
    items="$(programs__bus get-property $tray /StatusNotifierWatcher $tray RegisteredStatusNotifierItems)" || return 1
    mapfile -t names < <(grep -oE '"[A-Za-z0-9_:][A-Za-z0-9_.:-]*' <<< "$items" | tr -d '"')
    [[ "$items " == "as ${#names[@]} "* ]] || return 1
    for item in "${names[@]}"; do
        if owner="$(programs__on_bus GetConnectionUnixProcessID "$item")" && [[ "$owner" =~ ^u\ ([0-9]+)$ ]]; then
            HAS_ICON[${BASH_REMATCH[1]}]=1
        else
            [[ "$(programs__on_bus NameHasOwner "$item")" == "b false" ]] || return 1
        fi
    done
}

programs_can_tell() { programs__ask_hyprland && programs__ask_tray; }

programs__read() {
    local pid="$1" text="" name
    local -a f
    { IFS= read -r -d '' text < "$PROC/$pid/stat"; } 2>/dev/null || [[ -n "$text" ]] || return 1
    name="${text#*(}"
    read -ra f <<< "${text##*) }"
    [[ "${f[1]:-}" =~ ^[0-9]+$ && "${f[4]:-}" =~ ^-?[0-9]+$ && "${f[19]:-}" =~ ^[0-9]+$ ]] || return 1
    P_NAME[$pid]="${name%)*}"; P_PARENT[$pid]="${f[1]}"; P_BORN[$pid]="${f[19]}"
    P_KIDS[${f[1]}]+=" $pid"
    (( (f[4] >> 8 & 0xfff) < 136 || (f[4] >> 8 & 0xfff) > 143 )) || P_ON_TERMINAL[$pid]=1
}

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
            if [[ -z "$group" || ! -d "$CGROUPS$group" ]]; then
                [[ "$shown" != *ActiveState=active* ]] || return 1
                continue
            fi
            pids="$(cat "$CGROUPS$group/cgroup.procs" 2>/dev/null)" || { [[ ! -d "$CGROUPS$group" ]] || return 1; continue; }
            for pid in $pids; do
                [[ -n "${P_PARENT[$pid]:-}" ]] || programs__read "$pid" || { [[ ! -d "$PROC/$pid" ]] || return 1; continue; }
                P_UNIT[$pid]="$unit"
            done
            [[ "$member" != "$unit.scope" ]] || programs__unit_born "$unit" "$shown" || return 1
        done
    done
    for pid in "${!P_UNIT[@]}"; do
        pid="${P_PARENT[$pid]}"
        while (( pid > 1 )) && [[ -z "${P_PARENT[$pid]:-}" ]]; do
            programs__read "$pid" || return 1
            pid="${P_PARENT[$pid]}"
        done
    done
}

programs__unit_born() {
    local boot day pid
    if [[ "$2" =~ Description=rigger\ born=([0-9]+) ]]; then UNIT_BORN[$1]="${BASH_REMATCH[1]}"; return 0; fi
    boot="$(awk '/^btime [0-9]+$/ { print $2 }' "$PROC/stat")" && [[ -n "$boot" ]] || return 1
    day="$(sed -n 's/^ActiveEnterTimestamp=//p' <<< "$2")"
    [[ -n "$day" ]] && day="$(date -d "$day" +%s 2>/dev/null)" || return 1
    UNIT_BORN[$1]=$(( (day - boot) * 100 ))
    for pid in "${!P_UNIT[@]}"; do
        [[ "${P_UNIT[$pid]}" != "$1" ]] || (( P_BORN[$pid] >= UNIT_BORN[$1] )) || UNIT_BORN[$1]="${P_BORN[$pid]}"
    done
}

programs__born_with() {
    (( P_BORN[$1] - UNIT_BORN[$2] <= PROGRAMS_SETTLE ))
}

programs__is_autostart() {
    local parent="${P_PARENT[$1]}"
    local -a args
    [[ "${P_UNIT[$parent]:-}" == "${P_UNIT[$1]}" ]] || return 1
    mapfile -d '' -t args 2>/dev/null < "$PROC/$parent/cmdline"
    [[ "${args[0]:-}" == */sh || "${args[0]:-}" == sh ]] && [[ "${args[1]:-}" == -c ]] \
        && [[ "$(daemons_unit "${args[2]:-}")" == "${P_UNIT[$1]}" ]]
}

programs__is_panel() { [[ -n "${HAS_SURFACE[$1]:-}" ]]; }

programs__is_service() {
    programs__born_with "$1" "${P_UNIT[$1]}" || programs__is_panel "$1" || programs__is_autostart "$1"
}

programs__left_behind() {
    local parent="${P_PARENT[$1]}"
    [[ -z "${P_UNIT[$parent]:-}" && -n "${P_NAME[$parent]:-}" && "${P_NAME[$parent]}" != systemd ]] \
        && ! programs__born_with "$parent" "${P_UNIT[$1]}"
}

programs__keeps_terminal() {
    local kid
    for kid in ${P_KIDS[$1]:-}; do [[ -z "${P_ON_TERMINAL[$kid]:-}" ]] || return 0; done
    return 1
}

programs__is_program() {
    [[ -n "${HAS_WINDOW[$1]:-}${HAS_ICON[$1]:-}" ]] || programs__left_behind "$1" || programs__keeps_terminal "$1"
}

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

programs__tree() {
    local kid
    [[ -z "${P_UNIT[$1]:-}" ]] || echo "$1"
    for kid in ${P_KIDS[$1]:-}; do programs__tree "$kid"; done
}

PROGRAMS_MADE=0
programs__into_unit() {
    local unit="app-${RIGGER_UNIT_PREFIX}$1-${EPOCHSECONDS}-$(( ++PROGRAMS_MADE )).scope"
    timeout -k 0.2 1 busctl --user call org.freedesktop.systemd1 /org/freedesktop/systemd1 \
        org.freedesktop.systemd1.Manager StartTransientUnit 'ssa(sv)a(sa(sv))' "$unit" fail 3 \
        PIDs au $# "$@" TimeoutStopUSec t 10000000 CollectMode s inactive-or-failed 0 >/dev/null 2>&1
}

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
