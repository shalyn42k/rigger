
RIGGER_UNIT_PREFIX="${RIGGER_UNIT_PREFIX:-rigger-}"

daemons_unit() {
    local hash
    hash="$(printf '%s' "$1" | sha1sum | cut -c1-12)"
    echo "${RIGGER_UNIT_PREFIX}${hash}"
}

daemons_units() {
    systemctl --user list-units --type=scope --state="$1" --plain --no-legend "${RIGGER_UNIT_PREFIX}*" 2>/dev/null \
        | awk 'NF { sub(/\.scope$/, "", $1); print $1 }'
}

daemons_running() {
    daemons_units active
}

daemons_start() {
    local cmd="$1" unit stop="${RIGGER_STOP_TIMEOUT:-4}"
    [[ "$stop" =~ ^[1-9][0-9]*$ ]] || stop=4
    unit="$(daemons_unit "$cmd")"
    local born
    read -r born _ < /proc/uptime
    systemd-run --user --scope --collect --quiet --unit="$unit" \
        --description="rigger born=${born/./}: ${cmd//[[:cntrl:]]/ }" \
        --property=TimeoutStopSec="$stop" -- sh -c "$cmd" \
        >/dev/null 2>&1 &
    disown 2>/dev/null || true
}

daemons_stop() {
    (( $# )) || return 0
    local -a units=("${@/%/.scope}") still=()
    local -A asked=()
    local unit pid i rc=0

    for unit in "$@"; do asked["$unit"]=1; done

    systemctl --user stop "${units[@]}" >/dev/null 2>&1 &
    pid=$!
    for (( i = 0; i < 20; i++ )); do
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.05
    done
    if kill -0 "$pid" 2>/dev/null; then
        while read -r unit; do
            [[ -n "$unit" && -n "${asked[$unit]:-}" ]] && still+=("$unit.scope")
        done < <(daemons_units active,deactivating)
        if (( ${#still[@]} )); then
            systemctl --user kill --signal=TERM "${still[@]}" >/dev/null 2>&1 || true
        fi
    fi
    wait "$pid" || rc=1
    return $rc
}

daemons_notification_unit() {
    local out owner unit
    out="$(timeout -k 0.2 0.5 busctl --user --auto-start=no call org.freedesktop.DBus /org/freedesktop/DBus \
        org.freedesktop.DBus GetNameOwner s org.freedesktop.Notifications 2>/dev/null)" || return 0
    out="${out#*\"}"; owner="${out%\"*}"
    [[ "$owner" =~ ^:[0-9]+\.[0-9]+$ ]] || return 0
    out="$(timeout -k 0.2 0.5 busctl --user --auto-start=no status "$owner" 2>/dev/null)" || return 0
    unit="$(sed -n 's/^UserUnit=//p' <<< "$out")"
    case "$unit" in
        mako.service|swaync.service|dunst.service|dbus-*org.freedesktop.Notifications*.service)
            echo "$unit" ;;
    esac
}

DAEMONS_STOPPED=0
daemons_sync() {
    local file cmd unit rc=0
    local -a wanted=() unwanted=()
    local -A want_units=() is_running=()

    if [[ -z "${WAYLAND_DISPLAY:-}" ]]; then
        echo "daemons: no session (WAYLAND_DISPLAY is unset) — starting nothing" >&2
        return 1
    fi

    local t0 rc0 st
    sw_now; t0=$SW_NOW
    file="$(rigger_state_dir)/autostart"
    if [[ ! -f "$file" ]]; then
        echo "daemons: there is no autostart list ($file) — nothing stopped or started" >&2
        sw_span daemons.stop skip "$t0"
        sw_span daemons.start skip "$SW_NOW"
        return 1
    fi
    mapfile -d '' -t wanted < "$file"

    local envfile kv
    local -a pairs=()
    envfile="$(rigger_state_dir)/env"
    if [[ -f "$envfile" ]]; then
        mapfile -d '' -t pairs < "$envfile"
        for kv in "${pairs[@]}"; do
            [[ "$kv" == [A-Za-z_]*=* ]] && export "$kv"
        done
    fi

    for cmd in "${wanted[@]}"; do
        [[ -n "$cmd" ]] || continue
        want_units["$(daemons_unit "$cmd")"]="$cmd"
    done

    sw_now; t0=$SW_NOW; rc0=$rc
    while read -r unit; do
        [[ -n "$unit" ]] && is_running["$unit"]=1
    done < <(daemons_running)

    for unit in "${!is_running[@]}"; do
        [[ -n "${want_units[$unit]:-}" ]] || unwanted+=("$unit")
    done
    DAEMONS_STOPPED=${#unwanted[@]}
    local watcher=""
    local -a players=()
    (( ! ${#unwanted[@]} )) || mapfile -t players < <(players_playing)
    if (( ${#unwanted[@]} )) && [[ " $* " == *" ask "* && -z "${CLOSE_PROGRAMS:-}" ]]; then
        local again="run rigger daemons again" title="the rig's programs were not changed" close="" rig
        if [[ " $* " == *" switch "* ]]; then
            rig="$(active_name || true)"
            title="the switch to $rig is half done"; again="choose $rig again"
            close="rigger switch $(shell_word "$rig") --close-programs"
        fi
        sw_now; t0=$SW_NOW
        if ! programs_move "${unwanted[@]}"; then
            sw_span programs fail "$t0"
            programs_say_refused "$title" "$again" "$close"
            return 1
        fi
        sw_span programs ok "$t0"
        t0=$SW_NOW
    fi
    if [[ " $* " == *" ask "* && ( ${#unwanted[@]} -gt 0 || " $* " == *" leaving "* ) ]] && screen_locked; then
        echo "daemons: $LOCK_SAYS; nothing stopped or started: unlock and choose the rig again" >&2
        sw_span daemons.stop fail "$t0"
        return 1
    fi
    if (( ${#players[@]} )); then
        players_watch "${players[@]}"
        watcher=$PLAYERS_WATCH_PID
    fi
    daemons_stop "${unwanted[@]}" || rc=1
    if [[ " $* " == *" leaving "* ]]; then
        local notifier
        notifier="$(daemons_notification_unit)"
        if [[ -n "$notifier" ]]; then
            timeout -k 0.2 1 systemctl --user stop -- "$notifier" >/dev/null 2>&1 \
                || echo "daemons: $notifier did not stop within a second"
        fi
    fi
    if [[ -n "$watcher" ]]; then
        ( sleep 1; kill "$watcher" ) </dev/null >/dev/null 2>&1 &
        disown 2>/dev/null || true
    fi
    st=ok; (( rc == rc0 )) || st=fail
    sw_span daemons.stop "$st" "$t0"

    sw_now; t0=$SW_NOW; rc0=$rc
    for cmd in "${wanted[@]}"; do
        [[ -n "$cmd" ]] || continue
        unit="$(daemons_unit "$cmd")"
        [[ -n "${is_running[$unit]:-}" ]] && continue
        daemons_start "$cmd" || rc=1
    done
    st=ok; (( rc == rc0 )) || st=fail
    sw_span daemons.start "$st" "$t0"

    return $rc
}
