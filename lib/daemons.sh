# A rig's autostart as systemd scopes. Loaded with source, after lib/rigs.sh and
# lib/players.sh.
#
# The rig's config asked for a list of commands; rigger's entry point collected
# them instead of running them. This is what turns that list into processes, and
# what a switch uses to take the previous rig's processes down.
#
# Why scopes. A shell daemonizes: `qs -d` forks, detaches and leaves nothing to
# kill by pid. A scope is a cgroup, and a child stays in it even after setsid —
# measured on Hyprland 0.56.2: stopping the scope killed both the command and its
# detached child. That's the only way to reliably stop what a rig started.
#
# Why per command rather than per rig. Two rigs often share daemons (the clipboard
# watcher, the keyring, the polkit agent). Keyed by the command, a shared one is
# simply left running across a switch instead of being restarted for nothing.
#
# How they stop. All unwanted scopes go in one `systemctl stop`, so the switch
# waits for the slowest of them and not for the sum. One that is still there
# after a second gets one more SIGTERM, what a second Ctrl-C means to most
# programs: a night light that fades the colour back took 4 s after one SIGTERM
# and 0.2 s after two. No order between the old rig's programs is promised.

# The prefix every unit rigger creates carries. Overridable for one reason: a test
# that exercises real systemd must not be able to name — and therefore stop — a
# unit belonging to the session it runs in. That happened once, and it took down
# the author's shell mid-session.
RIGGER_UNIT_PREFIX="${RIGGER_UNIT_PREFIX:-rigger-}"

# The unit a command runs in. Derived from the command, so the same command always
# lands in the same unit and a switch can tell "already running" from "new".
daemons_unit() {
    local hash
    hash="$(printf '%s' "$1" | sha1sum | cut -c1-12)"
    echo "${RIGGER_UNIT_PREFIX}${hash}"
}

# The rigger scopes in the given states (comma separated).
daemons_units() {
    systemctl --user list-units --type=scope --state="$1" --plain --no-legend "${RIGGER_UNIT_PREFIX}*" 2>/dev/null \
        | awk 'NF { sub(/\.scope$/, "", $1); print $1 }'
}

# The rigger scopes that are up right now.
daemons_running() {
    daemons_units active
}

# Start one command in its own scope.
#
# Backgrounded on purpose: `systemd-run --scope` stays in the foreground for the
# whole life of the command, so waiting for it would mean waiting for the shell to
# exit. The environment is inherited — that's how the process gets WAYLAND_DISPLAY
# and the instance signature.
#
# The stop is bounded. On a switch the old rig's scopes are stopped with
# `systemctl stop`, which sends SIGTERM and waits for the scope to empty. One
# rig's daemon took about 13 s to clean up after SIGTERM, and the whole switch
# waited for it. TimeoutStopSec makes systemd SIGKILL whatever is left in the
# cgroup after that many seconds: the old rig is still fully gone before the
# new one starts, but a switch never waits longer than the bound. The variable
# exists for the tests; anything that is not a positive integer means 4.
daemons_start() {
    local cmd="$1" unit stop="${RIGGER_STOP_TIMEOUT:-4}"
    [[ "$stop" =~ ^[1-9][0-9]*$ ]] || stop=4
    unit="$(daemons_unit "$cmd")"
    # The hundredths of a second since the boot, for lib/programs.sh: what is much
    # younger than its unit is not the rig's.
    local born
    read -r born _ < /proc/uptime
    systemd-run --user --scope --collect --quiet --unit="$unit" \
        --description="rigger born=${born/./}: ${cmd//[[:cntrl:]]/ }" \
        --property=TimeoutStopSec="$stop" -- sh -c "$cmd" \
        >/dev/null 2>&1 &
    disown 2>/dev/null || true
}

# Stop these units, all at once, and wait until they are gone. Returns non-zero
# when the stop failed.
#
# The second SIGTERM goes only to units from this list, and only after they had
# a whole second undisturbed. A scope being stopped is `deactivating`, not
# `active`. A unit that left in the meantime makes `kill` fail, which is not a
# failure of the stop. What ignores both signals is killed by TimeoutStopSec.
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

# The notification daemon's unit, when it is a user service that D-Bus or
# systemd started: it lives outside rigger's scopes and would stay with the rig
# before. Empty otherwise.
#
# Only the units named here. Anything else that owns the name may sit in the
# session's own unit (a shell started by a key does), and stopping that ends the
# session.
daemons_notification_unit() {
    local out owner unit
    # The owner first, then its unit by the owner's own name: a question put to
    # org.freedesktop.Notifications itself would start the service. Half a second
    # each, a second for the question.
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

# Bring the running set in line with what the active rig asked for. With
# "leaving" among the arguments the rig is being left for another one, and its
# notification service goes too. With "ask", nothing is stopped behind a locked
# screen (screen_locked in bin/rigger); a login doesn't ask, since a rig that
# locks at start must still get its shell. With "ask" the person's programs are moved
# out first, too (lib/programs.sh); "switch" is only for the words of a refusal.
#
#   running \ wanted  → stopped
#   wanted \ running  → started, in the order the rig listed them
#   both              → left alone
#
# A one-shot command (hyprctl setcursor, gsettings …) has already exited by now and
# its scope is gone, so it lands in "wanted \ running" and runs again — which is
# what a switch wants: the new rig's cursor and GTK settings get applied.
# DAEMONS_STOPPED: how many of rigger's scopes the last call had to stop.
DAEMONS_STOPPED=0
daemons_sync() {
    local file cmd unit rc=0
    local -a wanted=() unwanted=()
    local -A want_units=() is_running=()

    # Daemons are started into a session. Without one there's nothing to start them
    # into, and starting them anyway would produce processes with no display.
    if [[ -z "${WAYLAND_DISPLAY:-}" ]]; then
        echo "daemons: no session (WAYLAND_DISPLAY is unset) — starting nothing" >&2
        return 1
    fi

    local t0 rc0 st
    sw_now; t0=$SW_NOW
    file="$(rigger_state_dir)/autostart"
    # No list is not an empty list: the rig's could not be written (a full disk),
    # and stopping everything on the strength of that would take the shell down.
    if [[ ! -f "$file" ]]; then
        echo "daemons: there is no autostart list ($file) — nothing stopped or started" >&2
        sw_span daemons.stop skip "$t0"
        sw_span daemons.start skip "$SW_NOW"
        return 1
    fi
    mapfile -d '' -t wanted < "$file"

    # The rig's hl.env, recorded by the entry point next to the autostart list.
    # On a hot switch this process was spawned before the config was re-read,
    # so Hyprland's new environment never reached it: a rig that starts its shell
    # as `qs -c $qsConfig` got `qs -c ""`. Exported here, so every command below
    # starts with the environment the rig asked for.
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
    # A sound engine that leaves with the old rig pauses players: note who is
    # Playing before the stop, and watch them until a second after it.
    local watcher=""
    local -a players=()
    (( ! ${#unwanted[@]} )) || mapfile -t players < <(players_playing)
    # Stopping a unit ends all that is in it, and what the person opened from the
    # rig's menu is in it too: out with that first, or nothing is stopped. Late, so
    # that what opens meanwhile is seen. Not at login ("ask" is not given): there is
    # nothing of theirs yet.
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
    # Later still, since what is stopped next may be the lock screen, and without it
    # Hyprland stays locked for good.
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
    # After the old scopes, so that nothing of theirs brings it back; before the
    # new ones, so that the new shell finds the name free.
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
