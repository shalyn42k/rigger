
rigs_config() { echo "${XDG_CONFIG_HOME:-$HOME/.config}/rigger/rigs.conf"; }

rigs__find_hypr() {
    local dir="$1" depth="${2:-1}" name sub out
    if [[ -f "$dir/hypr/hyprland.lua" ]]; then
        echo "$dir/hypr"
        return 0
    fi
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

RIG_DIR="" RIG_HYPR="" RIG_ROOT="" RIG_WHY=""

rigs__resolve() {
    local value="$1" rest part real folder="" up=0
    RIG_DIR="$value" RIG_HYPR="" RIG_ROOT="" RIG_WHY=""
    if [[ "$value" != */./* ]]; then
        if ! RIG_HYPR="$(rigs__find_hypr "$value")"; then
            RIG_WHY="no hypr/hyprland.lua (or hyprland.lua at the top) found in $value"
            return 1
        fi
        if [[ "$RIG_HYPR" == "$value" ]]; then RIG_ROOT="$value"; else RIG_ROOT="${RIG_HYPR%/*}"; fi
        return 0
    fi

    RIG_DIR="${value%%/./*}"
    rest="${value#*/./}/"
    while [[ -n "$rest" ]]; do
        part="${rest%%/*}"; rest="${rest#*/}"
        case "$part" in
            ""|.) ;;
            ..)   up=1; folder+="/.." ;;
            *)    folder+="/$part" ;;
        esac
    done
    RIG_HYPR="$RIG_DIR$folder"
    if [[ ! -f "$RIG_HYPR/hyprland.lua" ]]; then
        RIG_WHY="no hyprland.lua in $RIG_HYPR"
    else
        real="$(readlink -f -- "$RIG_DIR")"
        [[ $up == 0 && "$(readlink -f -- "$RIG_HYPR")/" == "$real"/* ]] \
            || RIG_WHY="its config folder leads out of the rig: $RIG_HYPR"
    fi
    if [[ -n "$RIG_WHY" ]]; then RIG_HYPR=""; return 1; fi
    [[ "$folder" != */hypr ]] || RIG_ROOT="${RIG_HYPR%/hypr}"
}

rigs__candidates() {
    local file
    while IFS= read -r -d '' file; do
        file="${file#"$1"/}"
        [[ "$file" != *[[:cntrl:]]* ]] || continue
        if [[ "$file" == */* ]]; then printf '%s\n' "${file%/*}"; else echo .; fi
    done < <(find -H "$1" \( -name .git -o -name node_modules \) -prune \
                 -o -name hyprland.lua \( -type f -o -type l \) -print0 2>/dev/null | LC_ALL=C sort -z)
}

rigs_is_entry() {
    [[ "$(readlink -f -- "$1/hyprland.lua")" == "$(readlink -f -- "$(links_entry_target)")" ]]
}

rigs_through_hypr() {
    local file="$1/hyprland.lua" own at="" next part target hops=0
    local -a todo more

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
        (( ++hops <= 40 )) || return 1
        target="$(readlink -- "$next")"
        [[ "$target" == /* ]] && at=""
        IFS=/ read -r -d '' -a more < <(printf '%s\0' "$target")
        todo=("${more[@]}" "${todo[@]}")
    done
    return 1
}

rigs_is_riggers_own() {
    rigs_is_entry "$1" || rigs_through_hypr "$1"
}

rigs_known() {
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

rigs_known_dir() {
    local real name path rest
    real="$(readlink -f -- "$1")" || return 1
    while IFS=$'\t' read -r name path rest; do
        [[ "$(readlink -f -- "$path")" == "$real" ]] || continue
        printf '%s\n' "$name"
        return 0
    done < <(rigs_entries 2>/dev/null)
    return 1
}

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

shell_path() {
    if [[ "$1" == "$HOME"/* ]]; then printf '~/%s' "$(shell_word "${1#"$HOME"/}")"
    else shell_word "$1"; fi
}

rigs__line_of() {
    local line key value n=0 conf
    conf="$(rigs_config)"
    [[ -f "$conf" ]] || return 1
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
            *)    [[ "$key" == "$1" && "${value%%/./*}" == "$2" ]] || continue ;;
        esac
        printf '%s:%s\n' "$n" "$line"
        return 0
    done < "$conf"
    return 1
}

rigs_own_message() {
    local path="$1" rig="${2:-}" hypr source="" link="" was name other ignored where at shared others="" word
    word="$(shell_word "$path")"
    hypr="$(links__config_home)/hypr"
    was="$(rigger_state_dir)/hypr-was-symlink"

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
        at="$(rigs_hypr "$rig")" || at="$(rigs__find_hypr "$path")" || at="$path"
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
        if [[ -n "$link" ]]; then
            echo "  Your config is a link; let rigger add the folder it points to:"
            printf '    rigger rigs add %s\n' "$(shell_word "$hypr")"
        elif [[ -n "$source" ]]; then
            echo "  Let rigger take a copy of your config instead:"
            printf '    rigger rigs add %s\n' "$(shell_word "$hypr")"
        fi
        if [[ -n "$rig" ]] && where="$(rigs__line_of "$rig" "$path")"; then
            shared=0
            if [[ "${where#*:}" =~ ^rigs[[:space:]]*= ]]; then
                while IFS=$'\t' read -r name other ignored; do
                    [[ "$name" != "$rig" && "$(rigs__line_of "$name" "$other")" == "$where" ]] || continue
                    shared=1
                    others+="$(printf '    %s = %s' "$name" "$other")"$'\n'
                done < <(rigs_entries 2>/dev/null)
            fi
            if (( shared )) && [[ "${path##*/}" == hypr && "${path%/*}" -ef "$(links__config_home)" ]]; then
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

rigs__strip_comment() {
    local line="$1"
    line="${line%%[[:space:]]#*}"
    [[ "$line" == \#* ]] && line=""
    printf '%s' "$line"
}

rigs_entries() {
    local conf name path hypr root real idx line key value from_scan sub
    conf="$(rigs_config)"
    [[ -f "$conf" ]] || return 0

    local -a e_name=() e_path=() e_hypr=() e_root=() e_scan=()
    local -a d_name=() d_dir=()
    local -A seen=() taken=()

    _rigs_add() {
        local name="$1" dir="$2" from_scan="$3" hypr root real idx replace
        if [[ "$name" == -* ]]; then
            d_name+=("$name"); d_dir+=("$dir")
            return 0
        fi
        if ! rigs__resolve "$dir"; then
            [[ "$from_scan" == 0 ]] || return 0
            echo "problem: rig \"$name\": $RIG_WHY" >&2
            [[ "$dir" == */./* ]] || return 0
            real="$(readlink -f -- "$RIG_DIR")" || return 0
            taken[$real]=1
            idx="${seen[$real]:-}"
            if [[ -n "$idx" && "${e_scan[$idx]}" == 1 ]]; then
                e_name[$idx]=""
                seen[$real]=""
            fi
            return 0
        fi
        dir="$RIG_DIR" hypr="$RIG_HYPR" root="$RIG_ROOT"
        real="$(readlink -f -- "$dir")"
        [[ "$from_scan" == 0 || -z "${taken[$real]:-}" ]] || return 0
        idx="${seen[$real]:-}"
        if [[ -n "$idx" ]]; then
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
            active|dotfiles) ;;
            *) _rigs_add "$key" "$value" 0 ;;
        esac
    done < "$conf"

    local i
    for i in "${!d_name[@]}"; do
        rigs__resolve "${d_dir[$i]}" || continue
        real="$(readlink -f -- "$RIG_DIR")"
        [[ -z "${seen[$real]:-}" ]] || continue
        echo "problem: rig \"${d_name[$i]}\": a name can't start with \"-\"; give it another on a line of its own: <name> = ${d_dir[$i]}" >&2
    done
    for i in "${!e_name[@]}"; do
        [[ -n "${e_name[$i]}" ]] || continue
        printf '%s\t%s\t%s\t%s\n' "${e_name[$i]}" "${e_path[$i]}" "${e_hypr[$i]}" "${e_root[$i]}"
    done
    unset -f _rigs_add
}

rigs__field() {
    local want="$1" field="$2" out
    out="$(rigs_entries 2>/dev/null | awk -F'\t' -v want="$want" -v f="$field" \
        '$1 == want && !found { print $f; found = 1 } END { exit !found }')" || return 1
    [[ -n "$out" ]] || return 1
    echo "$out"
}

rigs_path() { rigs__field "$1" 2; }

rigs_hypr() { rigs__field "$1" 3; }
rigs_root() { rigs__field "$1" 4; }

rigs_names() {
    rigs_entries 2>/dev/null | cut -f1
}

rigs_links() {
    local root name exclude
    rigs_hypr "$1" >/dev/null || return 1
    root="$(rigs_root "$1")" || return 0
    exclude="${XDG_CONFIG_HOME:-$HOME/.config}/rigger/rigs/$1/exclude"
    while IFS= read -r name; do
        [[ "$name" == .* ]] && continue
        [[ "$name" == "hypr" ]] && continue
        case "$name" in actions|patches|theme|rigger|hypr-shared) continue ;; esac
        [[ -d "$root/$name" ]] || continue
        if [[ -f "$exclude" ]] && grep -qx -- "$name" "$exclude"; then continue; fi
        echo "$name"
    done < <(ls -1A "$root" 2>/dev/null | LC_ALL=C sort)
}

rigs_state_dir() {
    echo "${XDG_STATE_HOME:-$HOME/.local/state}/rigswitch"
}

rigger_state_dir() {
    echo "${XDG_STATE_HOME:-$HOME/.local/state}/rigger"
}

SW_FILE=""
SW_T0=0
SW_NOW=0

sw_now() {
    local t="${EPOCHREALTIME//[.,]/}"
    SW_NOW=$(( 10#$t / 1000 - SW_T0 ))
}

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

sw_span() {
    [[ -n "$SW_FILE" ]] || return 0
    sw_now
    { printf '%s %s %s %s %s\n' "$1" "$2" "$3" "$SW_NOW" "$(( SW_NOW - $3 ))" >> "$SW_FILE"; } 2>/dev/null || true
}

sw_end() {
    [[ -n "$SW_FILE" ]] || return 0
    sw_now
    { printf 'active %s %s\n' "${1//[$'\n\r']/ }" "$SW_NOW" >> "$SW_FILE"; } 2>/dev/null || true
}

rigger_active() {
    local file="$(rigger_state_dir)/active" name
    if [[ -f "$file" ]]; then
        name="$(head -1 "$file")"
        [[ -n "$name" ]] && { echo "$name"; return 0; }
    fi
    return 1
}
