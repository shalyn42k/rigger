# Players that were playing go on playing. Loaded with source, before a switch
# stops anything (lib/daemons.sh calls it).
#
# A rig may run its own sound engine with its own virtual output. The engine
# goes with the rig, the output disappears, and a browser pauses the page's audio
# by itself. So the MPRIS players that are Playing before the stop are watched,
# and one seen Paused gets Play. The next rig's engine taking the stream over
# later does not pause it again.
#
# Sound with no MPRIS player stays paused if its program pauses it. A player that
# was paused or stopped before the switch is never on the list.
#
# Everything comes from the session bus through busctl, and every failure means
# "no players": no busctl, no bus, a hung or a closed player end nothing.

# busctl with the flags every call needs: never start a service, never wait long.
players_bus() {
    busctl --user --auto-start=no --timeout=1 "$@" 2>/dev/null
}

# The players on the bus. playerctld is a proxy for the others, not a player.
players_names() {
    players_bus list --no-legend --acquired \
        | awk '$1 ~ /^org\.mpris\.MediaPlayer2\.[A-Za-z0-9_.-]+$/ && $1 != "org.mpris.MediaPlayer2.playerctld" { print $1 }'
    return 0
}

# Playing, Paused or Stopped. `call`, not `get-property`: that one ignores
# --timeout, and a hung player held it for over 8 s.
players_status() {
    local out
    out="$(players_bus call "$1" /org/mpris/MediaPlayer2 org.freedesktop.DBus.Properties \
        Get ss org.mpris.MediaPlayer2.Player PlaybackStatus)" || return 1
    out="${out#*\"}"
    echo "${out%\"*}"
}

# The names of the players that are Playing. Asked all at once, so hung ones
# cost one timeout together, not one each.
players_playing() {
    command -v busctl >/dev/null 2>&1 || return 0
    local name
    local -a asking=()
    while read -r name; do
        { [[ "$(players_status "$name")" == Playing ]] && echo "$name"; } &
        asking+=($!)
    done < <(players_names)
    # By pid: a bare `wait` also reaches for the caller's last background job and
    # complains that it is not a child.
    if (( ${#asking[@]} )); then
        wait "${asking[@]}" || true    # "not Playing" is not a failure
    fi
    return 0
}

# Watch these players in the background and send Play to each one that turns up
# Paused, once. A name gone from the bus is dropped. Gives up after 5 s; the
# caller may end it sooner, its pid is left in PLAYERS_WATCH_PID.
#
# Its stdin, stdout and stderr are /dev/null: the switcher follows the output of
# `rigger switch`, and this must not hold it open.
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
