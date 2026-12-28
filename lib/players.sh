
players_bus() {
    busctl --user --auto-start=no --timeout=1 "$@" 2>/dev/null
}

players_names() {
    players_bus list --no-legend --acquired \
        | awk '$1 ~ /^org\.mpris\.MediaPlayer2\.[A-Za-z0-9_.-]+$/ && $1 != "org.mpris.MediaPlayer2.playerctld" { print $1 }'
    return 0
}

players_status() {
    local out
    out="$(players_bus call "$1" /org/mpris/MediaPlayer2 org.freedesktop.DBus.Properties \
        Get ss org.mpris.MediaPlayer2.Player PlaybackStatus)" || return 1
    out="${out#*\"}"
    echo "${out%\"*}"
}

players_playing() {
    command -v busctl >/dev/null 2>&1 || return 0
    local name
    local -a asking=()
    while read -r name; do
        { [[ "$(players_status "$name")" == Playing ]] && echo "$name"; } &
        asking+=($!)
    done < <(players_names)
    if (( ${#asking[@]} )); then
        wait "${asking[@]}" || true
    fi
    return 0
}

players_watch() {
    (
        set +e +o pipefail
        names=("$@")
        t="${EPOCHREALTIME//[.,]/}"
        end=$(( 10#$t + 5000000 ))
        while (( ${#names[@]} )); do
            left=()
            for name in "${names[@]}"; do
                t="${EPOCHREALTIME//[.,]/}"
                (( 10#$t < end )) || exit 0
                if status="$(players_status "$name")"; then
                    if [[ "$status" == Paused ]]; then
                        players_bus call "$name" /org/mpris/MediaPlayer2 org.mpris.MediaPlayer2.Player Play >/dev/null
                        continue
                    fi
                elif ! players_names | grep -qxF -- "$name"; then
                    continue
                fi
                left+=("$name")
            done
            names=("${left[@]}")
            sleep 0.1
        done
    ) </dev/null >/dev/null 2>&1 &
    PLAYERS_WATCH_PID=$!
    disown 2>/dev/null || true
}
