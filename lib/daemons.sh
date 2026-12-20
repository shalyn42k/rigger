# A rig's autostart as systemd scopes. Loaded with source, after lib/rigs.sh.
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

# The rigger scopes that are up right now.
daemons_running() {
    systemctl --user list-units --type=scope --state=active --plain --no-legend "${RIGGER_UNIT_PREFIX}*" 2>/dev/null \
        | awk 'NF { sub(/\.scope$/, "", $1); print $1 }'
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
    systemd-run --user --scope --collect --quiet --unit="$unit" \
        --property=TimeoutStopSec="$stop" -- sh -c "$cmd" \
        >/dev/null 2>&1 &
    disown 2>/dev/null || true
}

# Bring the running set in line with what the active rig asked for.
#
#   running \ wanted  → stopped
#   wanted \ running  → started, in the order the rig listed them
#   both              → left alone
#
# A one-shot command (hyprctl setcursor, gsettings …) has already exited by now and
# its scope is gone, so it lands in "wanted \ running" and runs again — which is
# what a switch wants: the new rig's cursor and GTK settings get applied.
daemons_sync() {
    local file cmd unit rc=0
    local -a wanted=()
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
    if [[ ! -f "$file" ]]; then
        sw_span daemons.stop skip "$t0"
        sw_span daemons.start skip "$SW_NOW"
        return 0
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
        [[ -n "${want_units[$unit]:-}" ]] && continue
        # Bounded by TimeoutStopSec, set in daemons_start: a slow daemon is
        # killed after a few seconds instead of holding the switch up.
        systemctl --user stop "$unit.scope" >/dev/null 2>&1 || rc=1
    done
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

# Stop everything rigger started. Used by uninstall — a switch never needs it,
# because sync already stops exactly what the new rig doesn't want.
daemons_stop_all() {
    local unit rc=0
    while read -r unit; do
        [[ -n "$unit" ]] || continue
        systemctl --user stop "$unit.scope" >/dev/null 2>&1 || rc=1
    done < <(daemons_running)
    return $rc
}
