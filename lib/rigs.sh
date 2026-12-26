# The rig registry for bash consumers. Loaded with source.
#
# The same rigs.conf that lib/rigs.lua reads, with the same semantics. A separate
# awk/bash implementation rather than a call to lua, for one reason: rigdo runs on
# every contract combo press, and starting an interpreter for a single config line
# is a noticeable delay on a path that has to be instant.
#
# The two are kept deliberately in step; drift between them shows up as a rig
# that one half can see and the other cannot.

# Path to the config: the user's one wins, the project's example is the fallback.
rigs_config() {
    local xdg="${XDG_CONFIG_HOME:-$HOME/.config}"
    if [[ -f "$xdg/rigger/rigs.conf" ]]; then
        echo "$xdg/rigger/rigs.conf"
    else
        # The example sits next to this module rather than at a hard-coded path:
        # the repository has to work from any directory.
        echo "$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)/rigs.conf.example"
    fi
}

# The hypr directory inside a rig folder, or a non-zero code.
#
# Depth first, siblings sorted, at most three levels down — the same walk as
# lib/rigs.lua, so both answer identically. Hidden directories are skipped except
# .config, which is where half the dotfiles repositories keep everything.
rigs__find_hypr() {
    local dir="$1" depth="${2:-1}" name sub out
    if [[ -f "$dir/hypr/hyprland.lua" ]]; then
        echo "$dir/hypr"
        return 0
    fi
    # Only the folder that was named, as in lib/rigs.lua: deeper down, a bare
    # hyprland.lua is a greeter's or a vendored example more often than not.
    if (( depth == 1 )) && [[ -f "$dir/hyprland.lua" ]]; then
        echo "$dir"
        return 0
    fi
    (( depth >= 3 )) && return 1

    while IFS= read -r name; do
        [[ "$name" == "node_modules" ]] && continue
        [[ "$name" == .* && "$name" != ".config" ]] && continue
        sub="$dir/$name"
        [[ -d "$sub" ]] || continue
        if out="$(rigs__find_hypr "$sub" $((depth + 1)))"; then
            echo "$out"
            return 0
        fi
    done < <(ls -1A "$dir" 2>/dev/null | LC_ALL=C sort)
    return 1
}

# Is <hypr dir>/hyprland.lua rigger's entry point itself (a folder rigger has
# taken, or a copy of it)? Needs lib/links.sh as well.
rigs_is_entry() {
    [[ "$(readlink -f -- "$1/hyprland.lua")" == "$(readlink -f -- "$(links_entry_target)")" ]]
}

# Does the way to <hypr dir>/hyprland.lua go through ~/.config/hypr?
# The way is walked one symlink at a time and not resolved as a whole: a
# ~/.config/hypr that links into ~/dotfiles/my/hypr doesn't stop a rig declared
# as ~/dotfiles/my, because that path never goes through ~/.config/hypr.
rigs_through_hypr() {
    local file="$1/hyprland.lua" own at="" next part target hops=0
    local -a todo more

    # ~/.config itself may be a link; the hypr in it is deliberately not followed.
    own="$(readlink -m -- "${XDG_CONFIG_HOME:-$HOME/.config}")/hypr"
    [[ "$file" == /* ]] || file="$PWD/$file"
    IFS=/ read -r -d '' -a todo < <(printf '%s\0' "$file")
    while (( ${#todo[@]} )); do
        part="${todo[0]}"; todo=("${todo[@]:1}")
        case "$part" in
            ""|.) continue ;;
            ..)   at="${at%/*}"; continue ;;
        esac
        next="$at/$part"
        [[ "$next" == "$own" || "$next" == "$own"/* ]] && return 0
        if [[ ! -L "$next" ]]; then
            at="$next"
            continue
        fi
        # A loop: the file can't be loaded at all, so there is nothing to refuse.
        (( ++hops <= 40 )) || return 1
        target="$(readlink -- "$next")"
        [[ "$target" == /* ]] && at=""
        IFS=/ read -r -d '' -a more < <(printf '%s\0' "$target")
        todo=("${more[@]}" "${todo[@]}")
    done
    return 1
}

# Would loading <hypr dir>/hyprland.lua load rigger itself, once rigger owns
# ~/.config/hypr? Such a rig can't work: the entry point would load itself.
rigs_is_riggers_own() {
    rigs_is_entry "$1" || rigs_through_hypr "$1"
}

# The rig whose config is already <hypr dir>, by the folder it really is, however
# it is reached. A rig that can't work (it is rigger's own folder) doesn't count.
rigs_known() {  # <hypr dir>
    local real name path hypr root
    real="$(readlink -f -- "$1")" || return 1
    while IFS=$'\t' read -r name path hypr root; do
        [[ "$(readlink -f -- "$hypr")" == "$real" ]] || continue
        rigs_is_riggers_own "$hypr" && continue
        printf '%s\n' "$name"
        return 0
    done < <(rigs_entries 2>/dev/null)
    return 1
}

# A word for a command that is shown to be copied. Quoted only when it has to be,
# and in a way bash and fish read the same: in single quotes, with every quote and
# backslash outside them ('it'\''s'). Inside, fish takes \' for a quote and goes on,
# so a name from a rig could end the word and add a command. Control characters are
# shown as "?": a name must not talk to the terminal.
shell_word() {
    local word="${1//[[:cntrl:]]/?}" out="" c i
    if [[ "$word" =~ ^[A-Za-z0-9_./:@%+,-]+$ ]]; then printf '%s' "$word"; return; fi
    for (( i = 0; i < ${#word}; i++ )); do
        c="${word:i:1}"
        [[ "$c" != [\'\\] ]] || c="'\\$c'"
        out+="$c"
    done
    printf "'%s'" "$out"
}

# The same for a path, with the home folder as ~ (which can't be inside quotes).
shell_path() {
    if [[ "$1" == "$HOME"/* ]]; then printf '~/%s' "$(shell_word "${1#"$HOME"/}")"
    else shell_word "$1"; fi
}

# The line of rigs.conf a rig comes from, as <number>:<line>: its own line, or the
# `rigs =` line of the folder it was found in.
rigs__line_of() {  # <rig name> <rig path>
    local line key value n=0 conf
    conf="$(rigs_config)"
    while IFS= read -r line || [[ -n "$line" ]]; do
        n=$((n + 1))
        line="${line#"${line%%[![:space:]]*}"}"
        line="$(rigs__strip_comment "$line")"
        line="${line%"${line##*[![:space:]]}"}"
        [[ "$line" == *=* ]] || continue
        key="${line%%=*}"; value="${line#*=}"
        key="${key%"${key##*[![:space:]]}"}"
        value="${value#"${value%%[![:space:]]*}"}"
        value="${value/#\~/$HOME}"
        case "$key" in
            active|dotfiles) continue ;;
            rigs) [[ "$value/$1" == "$2" ]] || continue ;;
            *)    [[ "$key" == "$1" && "$value" == "$2" ]] || continue ;;
        esac
        printf '%s:%s\n' "$n" "$line"
        return 0
    done < "$conf"
    return 1
}

# Why <path> was refused and what to do instead, on stderr. The second argument
# is the rig's name when a switch or an install was refused: another rig is then
# suggested, if there is one. Needs lib/links.sh as well.
rigs_own_message() {
    local path="$1" rig="${2:-}" hypr source="" link="" was name other ignored where at shared others="" word
    word="$(shell_word "$path")"
    hypr="$(links__config_home)/hypr"
    was="$(rigger_state_dir)/hypr-was-symlink"

    # Where the user's own config is now.
    if links__hypr_is_ours; then
        if links__link_is_latest; then
            link="$(cat "$was")"
            [[ "$link" == /* ]] || link="$(links__config_home)/$link"
            link="$(readlink -m -- "$link")"
        elif [[ -e "$hypr.pre-rig" ]]; then
            source="$hypr.pre-rig"
        fi
    elif [[ -L "$hypr" ]]; then
        link="$(readlink -m -- "$hypr")"
    elif [[ -d "$hypr" ]]; then
        source="$hypr"
    fi

    {
        at="$(rigs__find_hypr "$path")" || at="$path"
        if rigs_through_hypr "$at" && [[ ! "$at" -ef "$hypr" ]]; then
            printf 'rigger: %s is inside ~/.config/hypr, and rigger takes that folder over.\n' "$word"
            echo "  Move that rig somewhere else and add it from there."
            source="" link=""
        elif ! rigs_through_hypr "$at" && rigs_is_entry "$at"; then
            printf "rigger: %s is a copy of rigger's own folder, not a config of yours.\n" "$word"
        elif [[ -z "$source$link" ]]; then
            printf "rigger: %s is rigger's own folder, not a config of yours.\n" "$word"
        else
            printf 'rigger: %s is the config Hyprland runs now, and rigger takes that folder over.\n' "$word"
        fi
        # lib/adopt.sh does the copying, from wherever the config is now.
        if [[ -n "$link" ]]; then
            echo "  Your config is a link; let rigger add the folder it points to:"
            printf '    rigger rigs add %s\n' "$(shell_word "$hypr")"
        elif [[ -n "$source" ]]; then
            echo "  Let rigger take a copy of your config instead:"
            printf '    rigger rigs add %s\n' "$(shell_word "$hypr")"
        fi
        if [[ -n "$rig" ]] && where="$(rigs__line_of "$rig" "$path")"; then
            # A `rigs =` line that gives other rigs too has to stay.
            shared=0
            if [[ "${where#*:}" =~ ^rigs[[:space:]]*= ]]; then
                while IFS=$'\t' read -r name other ignored; do
                    [[ "$name" != "$rig" && "$(rigs__line_of "$name" "$other")" == "$where" ]] || continue
                    shared=1
                    others+="$(printf '    %s = %s' "$name" "$other")"$'\n'
                done < <(rigs_entries 2>/dev/null)
            fi
            if (( shared )) && [[ "${path##*/}" == hypr && "${path%/*}" -ef "$(links__config_home)" ]]; then
                # The folder of rigs is ~/.config: the config can't be taken out.
                printf '  Then, instead of line %s of %s, "%s", write a line for each other rig, or this comes back:\n%s' \
                    "${where%%:*}" "$(rigs_config)" "${where#*:}" "$others"
            elif (( shared )); then
                printf '  The folder in line %s of %s has other rigs too: take %s out of it, or this comes back.\n' \
                    "${where%%:*}" "$(rigs_config)" "$word"
            else
                printf '  Then take out line %s of %s, or this comes back: "%s"\n' \
                    "${where%%:*}" "$(rigs_config)" "${where#*:}"
            fi
        fi
        if [[ -n "$rig" ]]; then
            while IFS=$'\t' read -r name ignored other ignored; do
                [[ "$name" == "$rig" ]] && continue
                rigs_is_riggers_own "$other" && continue
                printf '  or switch to another rig: rigger switch %s\n' "$(shell_word "$name")"
                break
            done < <(rigs_entries 2>/dev/null)
        fi
    } >&2
}

# A line without its comment. A "#" at the start of the line, or after a space or
# a tab, starts a comment that runs to the end; a "#" inside a word stays (a path
# like ~/dots#2). Same rule as strip_comment in lib/rigs.lua.
rigs__strip_comment() {
    local line="$1"
    line="${line%%[[:space:]]#*}"
    [[ "$line" == \#* ]] && line=""
    printf '%s' "$line"
}

# Every declared rig as <name>TAB<path>TAB<hypr>TAB<root>, in file order.
#
# Problems (a declared folder that isn't a rig) go to stderr prefixed with
# "problem: " — the caller decides whether to show them, but nothing is dropped
# silently: a typo in the config would otherwise look like a rig with no binds.
rigs_entries() {
    local conf name path hypr root real idx line key value from_scan sub
    conf="$(rigs_config)"
    [[ -f "$conf" ]] || return 0

    local -a e_name=() e_path=() e_hypr=() e_root=() e_scan=()
    local -a d_name=() d_dir=()
    local -A seen=()

    _rigs_add() {
        local name="$1" dir="$2" from_scan="$3" hypr root real idx replace
        # `rigger switch -x` reads the name as an option. Judged after the whole
        # file is read: another line may give the folder a name that works.
        if [[ "$name" == -* ]]; then
            d_name+=("$name"); d_dir+=("$dir")
            return 0
        fi
        if ! hypr="$(rigs__find_hypr "$dir")"; then
            [[ "$from_scan" == 1 ]] \
                || echo "problem: rig \"$name\": no hypr/hyprland.lua (or hyprland.lua at the top) found in $dir" >&2
            return 0
        fi
        # A config at the top of the folder is its own root (see lib/rigs.lua):
        # its parent is the folder of rigs, not something to hand over.
        if [[ "$hypr" == "$dir" ]]; then root="$dir"; else root="${hypr%/*}"; fi
        real="$(readlink -f -- "$dir")"
        idx="${seen[$real]:-}"
        if [[ -n "$idx" ]]; then
            # The same folder arrived twice: through a scan and as a line, or as a
            # symlink next to the rigs (the active-rig link usually lives there).
            # The explicit name wins; between two scanned ones the real directory
            # wins over the symlink.
            replace=0
            if [[ "$from_scan" == 0 && "${e_scan[$idx]}" == 1 ]]; then
                replace=1
            elif [[ "$from_scan" == 1 && "${e_scan[$idx]}" == 1 && -L "${e_path[$idx]}" && ! -L "$dir" ]]; then
                replace=1
            fi
            (( replace )) || return 0
            e_name[$idx]=""
        fi
        e_name+=("$name"); e_path+=("$dir"); e_hypr+=("$hypr")
        e_root+=("$root"); e_scan+=("$from_scan")
        seen[$real]=$(( ${#e_name[@]} - 1 ))
    }

    local n=0
    while IFS= read -r line || [[ -n "$line" ]]; do
        n=$((n + 1))
        line="${line#"${line%%[![:space:]]*}"}"
        line="$(rigs__strip_comment "$line")"
        line="${line%"${line##*[![:space:]]}"}"
        [[ -z "$line" || "$line" == \#* ]] && continue

        if [[ "$line" != *=* ]]; then
            echo "rigs $conf:$n: expected \"<name> = <path>\", got \"$line\"" >&2
            return 1
        fi
        key="${line%%=*}"; value="${line#*=}"
        key="${key%"${key##*[![:space:]]}"}"
        value="${value#"${value%%[![:space:]]*}"}"
        value="${value/#\~/$HOME}"

        case "$key" in
            rigs)
                while IFS= read -r sub; do
                    [[ -d "$value/$sub" ]] || continue
                    _rigs_add "$sub" "$value/$sub" 1
                done < <(ls -1A "$value" 2>/dev/null | LC_ALL=C sort)
                ;;
            active|dotfiles) ;;   # directives, not rigs
            *) _rigs_add "$key" "$value" 0 ;;
        esac
    done < "$conf"

    local i
    for i in "${!d_name[@]}"; do
        rigs__find_hypr "${d_dir[$i]}" >/dev/null || continue
        real="$(readlink -f -- "${d_dir[$i]}")"
        [[ -z "${seen[$real]:-}" ]] || continue
        echo "problem: rig \"${d_name[$i]}\": a name can't start with \"-\"; give it another on a line of its own: <name> = ${d_dir[$i]}" >&2
    done
    for i in "${!e_name[@]}"; do
        [[ -n "${e_name[$i]}" ]] || continue
        printf '%s\t%s\t%s\t%s\n' "${e_name[$i]}" "${e_path[$i]}" "${e_hypr[$i]}" "${e_root[$i]}"
    done
    unset -f _rigs_add
}

# One field of one rig. Field: 2 = path, 3 = hypr, 4 = root.
rigs__field() {
    local want="$1" field="$2" out
    # awk reads to the end rather than leaving at the match: an early exit kills
    # rigs_entries with SIGPIPE mid-write, and under the callers' pipefail that
    # turns a rig that is there into "no such rig" — at random, more often the
    # more rigs there are.
    out="$(rigs_entries 2>/dev/null | awk -F'\t' -v want="$want" -v f="$field" \
        '$1 == want && !found { print $f; found = 1 } END { exit !found }')" || return 1
    [[ -n "$out" ]] || return 1
    echo "$out"
}

# A rig's path by name. An undeclared name gives empty output and a non-zero code.
rigs_path() { rigs__field "$1" 2; }

# The rig's hypr directory and the config root next to it.
rigs_hypr() { rigs__field "$1" 3; }
rigs_root() { rigs__field "$1" 4; }

# The names of all declared rigs, one per line, in file order.
rigs_names() {
    rigs_entries 2>/dev/null | cut -f1
}

# The directories this rig hands over to ~/.config: everything next to hypr, minus
# what can't be a config directory. Nothing has to be listed by hand.
rigs_links() {
    local root name exclude
    root="$(rigs_root "$1")" || return 1
    # Directories that shouldn't go to ~/.config after all — a vendored copy of a
    # shell's source, or something the person keeps the same in every rig. Kept on
    # rigger's side so the rig itself stays untouched.
    exclude="${XDG_CONFIG_HOME:-$HOME/.config}/rigger/rigs/$1/exclude"
    while IFS= read -r name; do
        [[ "$name" == .* ]] && continue
        [[ "$name" == "hypr" ]] && continue
        # rigger and hypr-shared are rigger's own places in ~/.config.
        case "$name" in actions|patches|theme|rigger|hypr-shared) continue ;; esac
        [[ -d "$root/$name" ]] || continue
        if [[ -f "$exclude" ]] && grep -qx -- "$name" "$exclude"; then continue; fi
        echo "$name"
    done < <(ls -1A "$root" 2>/dev/null | LC_ALL=C sort)
}

# A directive's value, or a non-zero code. Directives aren't rigs.
rigs_directive() {
    local key="$1" conf value
    conf="$(rigs_config)"
    value="$(awk -F= -v want="$key" '
        {
            if (match($0, /(^|[[:space:]])#/)) $0 = substr($0, 1, RSTART - 1)
            key = $1
            sub(/^[[:space:]]+/, "", key); sub(/[[:space:]]+$/, "", key)
            if (key != want) next
            sub(/^[^=]*=[[:space:]]*/, "")
            sub(/[[:space:]]+$/, "")
            print; exit
        }' "$conf")"
    [[ -n "$value" ]] || return 1
    echo "${value/#\~/$HOME}"
}

# The active rig symlink from the old layout. It lives next to the rigs because
# they're personal and the project is shared.
rigs_active_link() {
    [[ -n "${RIGS_ACTIVE_LINK:-}" ]] && { echo "$RIGS_ACTIVE_LINK"; return; }
    local value
    value="$(rigs_directive active)" \
        || { echo "rigs: rigs.conf has no \"active = <path>\" line" >&2; return 1; }
    echo "$value"
}

# The active rig's name, or an empty string and a non-zero code.
rigs_active() {
    local link
    link="$(rigs_active_link)"
    [[ -L "$link" ]] || return 1
    basename "$(readlink -f "$link")"
}

# The switcher's state directory: what it remembers between runs.
rigs_state_dir() {
    echo "${XDG_STATE_HOME:-$HOME/.local/state}/rigswitch"
}

# Rigger's own state: the active rig, the links it created, the commands the
# active rig asked to start. Everything that has to survive a reboot but belongs
# to rigger rather than to a rig.
rigger_state_dir() {
    echo "${XDG_STATE_HOME:-$HOME/.local/state}/rigger"
}

# ── switch timings ─────────────────────────────────────────────────────────
#
# `rigger switch` writes where its time went to <state dir>/last-switch, and the
# overlay appends its own lines. It is a measuring tool, never part of the
# switch: every write ignores failure, nothing here forks (but the rotation's mv calls), and the lines the
# overlay parses on stdout are not touched. Without sw_begin (SW_FILE empty)
# every function below does nothing.
SW_FILE=""
SW_T0=0
SW_NOW=0

# Milliseconds since the switch started, in SW_NOW. EPOCHREALTIME is a bash
# variable, so there is no process to start; its decimal separator follows the
# locale, hence both . and , are stripped.
sw_now() {
    local t="${EPOCHREALTIME//[.,]/}"
    SW_NOW=$(( 10#$t / 1000 - SW_T0 ))
}

# Start a fresh file: `switch <old> -> <new> <local time>`. Names come from a
# rig registry, so they are only ever printed as data, on one line. The previous
# files are kept first: last-switch becomes last-switch.1, that one .2, and so on
# up to .9, so the last ten switches can be compared. A failed mv is ignored.
sw_begin() {
    local old="${1//[$'\n\r']/ }" new="${2//[$'\n\r']/ }" t="${EPOCHREALTIME//[.,]/}"
    SW_T0=$(( 10#$t / 1000 ))
    SW_FILE="$(rigger_state_dir)/last-switch"
    local i
    for (( i = 8; i >= 0; i-- )); do
        if (( i == 0 )); then
            mv -f "$SW_FILE" "$SW_FILE.1" 2>/dev/null || true
        else
            mv -f "$SW_FILE.$i" "$SW_FILE.$(( i + 1 ))" 2>/dev/null || true
        fi
    done
    { printf 'switch %s -> %s %(%Y-%m-%dT%H:%M:%S%z)T\n' "$old" "$new" -1 > "$SW_FILE"; } 2>/dev/null || true
}

# One line: <name> <status> <start_ms> <end_ms> <duration_ms>, the end being now.
sw_span() {
    [[ -n "$SW_FILE" ]] || return 0
    sw_now
    { printf '%s %s %s %s %s\n' "$1" "$2" "$3" "$SW_NOW" "$(( SW_NOW - $3 ))" >> "$SW_FILE"; } 2>/dev/null || true
}

# The last line: `active <name> <total_ms>`.
sw_end() {
    [[ -n "$SW_FILE" ]] || return 0
    sw_now
    { printf 'active %s %s\n' "${1//[$'\n\r']/ }" "$SW_NOW" >> "$SW_FILE"; } 2>/dev/null || true
}

# The active rig's name.
#
# The state file is the source of truth — the switch writes it and the entry point
# reads it. The old `active` symlink is the fallback, so a session that started
# before rigger owned its own state still answers correctly.
rigger_active() {
    local file="$(rigger_state_dir)/active" name
    if [[ -f "$file" ]]; then
        name="$(head -1 "$file")"
        [[ -n "$name" ]] && { echo "$name"; return 0; }
    fi
    rigs_active
}
