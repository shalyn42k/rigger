
links_manifest() {
    echo "$(rigger_state_dir)/links"
}

links__record() {
    echo "$(rigger_state_dir)/links.to"
}

LINKS_MARKER="# links.to"

state_new() {
    { cat > "$1.new"; } 2>/dev/null && return 0
    rm -f -- "$1.new"
    return 1
}

state_put() {
    state_new "$1" || return 1
    mv -T -- "$1.new" "$1" && return 0
    rm -f -- "$1.new"
    return 1
}

links__unwritable() {
    echo "links: the state folder can't be written: $(rigger_state_dir)" >&2
}

LINKS_LISTED=()
LINKS_RECORDED=0
declare -gA LINKS_TO=() LINKS_OURS=()

links__note() {
    [[ $'\n'"${LINKS_TO[$1]:-}" == *$'\n'"$2"$'\n'* ]] || LINKS_TO["$1"]+="$2"$'\n'
}

links__read() {
    local manifest record line link target now
    manifest="$(links_manifest)"
    record="$(links__record)"
    LINKS_LISTED=() LINKS_RECORDED=0 LINKS_TO=() LINKS_OURS=()
    if [[ -f "$manifest" ]]; then
        while IFS= read -r line; do
            case "$line" in
                "$LINKS_MARKER") LINKS_RECORDED=1 ;;
                ''|'#'*) ;;
                *) LINKS_LISTED+=("$line") ;;
            esac
        done < "$manifest"
    fi
    if (( LINKS_RECORDED )) && [[ -f "$record" ]]; then
        while IFS=$'\t' read -r link target; do
            [[ -n "$link" && -n "$target" ]] && links__note "$link" "$target"
        done < "$record"
    fi
    for link in "${LINKS_LISTED[@]}"; do
        [[ -L "$link" ]] || continue
        now="$(readlink "$link")"
        (( LINKS_RECORDED )) || links__note "$link" "$now"
        if [[ $'\n'"${LINKS_TO[$link]:-}" == *$'\n'"$now"$'\n'* ]]; then LINKS_OURS["$link"]=1; fi
    done
    return 0
}

links__save() {
    local link rest
    state_put "$(links__record)" < <(
        for link in "$@"; do
            rest="${LINKS_TO[$link]:-}"
            while [[ -n "$rest" ]]; do
                printf '%s\t%s\n' "$link" "${rest%%$'\n'*}"
                rest="${rest#*$'\n'}"
            done
        done) || return 1
    state_put "$(links_manifest)" < <((( $# == 0 )) || printf '%s\n' "$@" "$LINKS_MARKER")
}

links__config_home() {
    echo "${XDG_CONFIG_HOME:-$HOME/.config}"
}

links_entry_target() {
    local cfg here
    cfg="$(links__config_home)"
    if [[ -e "$cfg/hypr-shared/entry.lua" ]]; then
        echo "$cfg/hypr-shared/entry.lua"
        return
    fi
    here="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)"
    echo "$here/.config/hypr-shared/entry.lua"
}

links__hypr_is_ours() {
    local dir="${1:-$(links__config_home)/hypr}" link
    link="$dir/hyprland.lua"
    [[ -d "$dir" && ! -L "$dir" && -L "$link" ]] || return 1
    [[ "$(readlink "$link")" == */hypr-shared/entry.lua ]] && return 0
    [[ "$(readlink -f "$link")" == "$(readlink -f "$(links_entry_target)")" ]]
}

links__was() {
    echo "$(rigger_state_dir)/hypr-was-symlink"
}

links__link_is_latest() {
    local was pre
    was="$(links__was)"
    pre="$(links__config_home)/hypr.pre-rig"
    [[ -s "$was" ]] || return 1
    [[ -e "$was.newer" ]] || [[ ! -e "$pre" && ! -L "$pre" ]]
}

links__retire_was() {
    local was
    was="$(links__was)"
    if [[ -e "$was" ]]; then mv -f -T -- "$was" "$was.old" || return 1; fi
    rm -f -- "$was.newer"
}

links_plan() {
    local rig="$1" cfg hypr root name
    cfg="$(links__config_home)"
    hypr="$(rigs_hypr "$rig")" || return 1
    root="$(rigs_root "$rig")" || root=""

    while IFS= read -r name; do
        [[ "$name" == "hyprland.lua" ]] && continue
        printf '%s\t%s\n' "$hypr/$name" "$cfg/hypr/$name"
    done < <(ls -1A "$hypr" 2>/dev/null | LC_ALL=C sort)

    while IFS= read -r name; do
        printf '%s\t%s\n' "$root/$name" "$cfg/$name"
    done < <(rigs_links "$rig")
}

links_preflight() {
    local rig="$1" cfg target link backup hypr rc=0
    cfg="$(links__config_home)"

    if hypr="$(rigs_hypr "$rig")" && rigs_is_riggers_own "$hypr"; then
        rigs_own_message "$(rigs_path "$rig")" "$rig"
        return 1
    fi

    if [[ -e "$cfg/hypr" && ! -d "$cfg/hypr" && ! -L "$cfg/hypr" ]]; then
        echo "preflight: $cfg/hypr is a file, not a directory" >&2
        rc=1
    fi
    if [[ -d "$cfg/hypr" && ! -L "$cfg/hypr" ]] && ! links__hypr_is_ours; then
        if [[ -e "$cfg/hypr.pre-rig" || -L "$cfg/hypr.pre-rig" ]]; then
            echo "preflight: $cfg/hypr isn't rigger's and $cfg/hypr.pre-rig is already taken" >&2
            rc=1
        fi
    fi

    while IFS=$'\t' read -r target link; do
        [[ -n "$link" ]] || continue
        [[ -L "$link" ]] && continue
        [[ -e "$link" ]] || continue
        backup="$link.pre-rig"
        if [[ -e "$backup" || -L "$backup" ]]; then
            echo "preflight: $link is not a symlink and $backup is already taken" >&2
            rc=1
        fi
    done < <(links_plan "$rig")

    return $rc
}

LINKS_AFTER="" LINKS_AT=""
declare -gA LINKS_PLANNED=() LINKS_LISTS=()

links_after() {
    local rig="$1" path cfg top target link
    cfg="$(links__config_home)"
    path="$(realpath -sm -- "$2")"
    LINKS_AT="$2"
    [[ "$path" == "$cfg"/* ]] || return 0
    LINKS_AT="$path"

    if [[ "$LINKS_AFTER" != "$rig" ]]; then
        links__read
        LINKS_PLANNED=() LINKS_LISTS=()
        for link in "${LINKS_LISTED[@]}"; do LINKS_LISTS["$link"]=1; done
        while IFS=$'\t' read -r target link; do
            [[ -z "$link" ]] || LINKS_PLANNED["$link"]="$target"
        done < <(links_plan "$rig")
        LINKS_PLANNED["$cfg/hypr/hyprland.lua"]="$(links_entry_target)"
        LINKS_AFTER="$rig"
    fi

    top="${path#"$cfg"/}"
    case "$top" in
        hypr/*) top="${top#hypr/}"; top="hypr/${top%%/*}" ;;
        *)      top="${top%%/*}" ;;
    esac
    link="$cfg/$top"
    if [[ -n "${LINKS_PLANNED[$link]:-}" ]]; then
        LINKS_AT="${LINKS_PLANNED[$link]}${path#"$link"}"
    elif [[ "$top" == hypr ]]; then
        LINKS_AT="$(rigs_hypr "$rig")"
    elif [[ "$top" == hypr/* ]] && ! links__hypr_is_ours; then
        LINKS_AT=""
    elif [[ "$top" != hypr-shared && -n "${LINKS_OURS[$link]:-}" ]] \
        || [[ ! -e "$link" && ! -L "$link" && -n "${LINKS_LISTS[$link]:-}" ]]; then
        LINKS_AT=""
        if [[ -e "$link.pre-rig" || -L "$link.pre-rig" ]]; then LINKS_AT="$link.pre-rig${path#"$link"}"; fi
    fi
    [[ -n "$LINKS_AT" ]]
}

links__claim() {
    local target="$1" link="$2" backup="$2.pre-rig"
    if [[ ( -e "$link" || -L "$link" ) && -z "${LINKS_OURS[$link]:-}" ]]; then
        [[ -L "$link" && "$(readlink "$link")" == "$target" ]] && return 2
        if [[ ! -e "$backup" && ! -L "$backup" ]]; then
            mv -T -- "$link" "$backup" || return 1
        elif [[ -L "$link" ]]; then
            echo "links: $link was a link to $(readlink "$link"); replaced, because $backup is already taken" >&2
        else
            echo "links: $link is not a symlink and $backup is already taken; leaving both alone" >&2
            return 1
        fi
    fi
    mkdir -p "$(dirname "$link")"
    ln -sfnT "$target" "$link"
}

links__take_away() {
    local link="$1" backup="$1.pre-rig"
    if [[ -L "$link" ]]; then
        rm -f "$link" || return 1
    fi
    [[ -e "$backup" || -L "$backup" ]] || return 0
    [[ ! -e "$link" && ! -L "$link" ]] || return 1
    mv -T -- "$backup" "$link"
}

links__release() {
    if [[ -L "$1" && -z "${LINKS_OURS[$1]:-}" ]]; then
        [[ ! -e "$1.pre-rig" && ! -L "$1.pre-rig" ]]
        return
    fi
    links__take_away "$1"
}

links__build_hypr() {
    [[ ! -L "$1" ]] || rm -f -- "$1" || return 1
    mkdir -p "$1" && ln -sfnT -- "$2" "$1/hyprland.lua"
}

links_apply() {
    local rig="$1" cfg plan target link entry was new rc=0 claimed
    cfg="$(links__config_home)"
    new="$cfg/.hypr-rigger-new"

    links_preflight "$rig" || return 1
    plan="$(links_plan "$rig")" || return 1
    entry="$(links_entry_target)"
    links__read

    local -a paths=() final=("$cfg/hypr/hyprland.lua") left=()
    local -A wanted=() seen=()
    links__note "$cfg/hypr/hyprland.lua" "$entry"
    while IFS=$'\t' read -r target link; do
        [[ -n "$link" ]] || continue
        wanted["$link"]=1
        links__note "$link" "$target"
    done <<<"$plan"
    for link in "${LINKS_LISTED[@]}" "$cfg/hypr/hyprland.lua" "${!wanted[@]}"; do
        [[ -n "${seen[$link]:-}" ]] || paths+=("$link")
        seen["$link"]=1
    done
    mkdir -p "$(rigger_state_dir)" && links__save "${paths[@]}" || { links__unwritable; return 1; }

    if [[ -L "$cfg/hypr" ]]; then
        was="$(readlink "$cfg/hypr")" || return 1
        state_put "$(links__was)" <<<"$was" || { links__unwritable; return 1; }
        if [[ -e "$cfg/hypr.pre-rig" || -L "$cfg/hypr.pre-rig" ]]; then
            : > "$(links__was).newer" || return 1
        else
            rm -f -- "$(links__was).newer"
        fi
        links__build_hypr "$new" "$entry" || return 1
        rm -f "$cfg/hypr" || return 1
        mv -T -- "$new" "$cfg/hypr" || return 1
    elif [[ -d "$cfg/hypr" ]]; then
        if ! links__hypr_is_ours; then
            mv -T -- "$cfg/hypr" "$cfg/hypr.pre-rig" || return 1
            links__retire_was || return 1
        fi
    elif [[ -d "$new" || -L "$new" ]]; then
        links__build_hypr "$new" "$entry" || return 1
        mv -T -- "$new" "$cfg/hypr" || return 1
    else
        links__retire_was || return 1
    fi
    mkdir -p "$cfg/hypr"
    ln -sfnT "$entry" "$cfg/hypr/hyprland.lua"

    for link in "${LINKS_LISTED[@]}"; do
        [[ -n "${wanted[$link]:-}" ]] && continue
        [[ "$link" == "$cfg/hypr/hyprland.lua" ]] && continue
        [[ "$link" == "$cfg/hypr-shared" ]] && continue
        links__release "$link" || left+=("$link")
    done

    while IFS=$'\t' read -r target link; do
        [[ -n "$link" ]] || continue
        claimed=0
        links__claim "$target" "$link" || claimed=$?
        case $claimed in
            0) final+=("$link"); LINKS_TO["$link"]="$target"$'\n' ;;
            2) ;;
            *) left+=("$link"); rc=1 ;;
        esac
    done <<<"$plan"

    links__save "${final[@]}" "${left[@]}" || true

    return $rc
}

links__short() {
    local path="$1"
    [[ "$path" == "$HOME"/* ]] && path="~${path#"$HOME"}"
    printf '%s' "$path"
}

links__free_name() {
    local name="$1" n=2
    while [[ -e "$name" || -L "$name" ]]; do
        name="$1-$n"; n=$((n + 1))
    done
    echo "$name"
}

links__set_aside() {
    local old
    old="$(links__free_name "$(links__config_home)/.hypr-rigger-old")"
    mv -T -- "$1" "$old" && return 0
    LINKS_FAILED+=("$(links__short "$1"): couldn't be renamed to $(links__short "$old")")
    return 1
}

links__tidy() {
    local cfg new
    cfg="$(links__config_home)"
    new="$cfg/.hypr-rigger-new"
    if [[ -L "$new" ]]; then
        rm -f "$new" || { LINKS_FAILED+=("$(links__short "$new"): couldn't be removed"); return 1; }
    elif [[ -d "$new" ]]; then
        links__set_aside "$new" || return 1
    fi
    if links__hypr_is_ours "$cfg/hypr.pre-rig"; then
        links__set_aside "$cfg/hypr.pre-rig" || return 1
    fi
}

links__take_place() {
    local src="$1" hypr old
    hypr="$(links__config_home)/hypr"
    if [[ "$2" == exchange ]] && mv --exchange -T -- "$src" "$hypr" 2>/dev/null; then
        links__set_aside "$src" || LINKS_UNCLEAN=1
        return 0
    fi
    old="$(links__free_name "$(links__config_home)/.hypr-rigger-old")"
    mv -T -- "$hypr" "$old" || return 1
    mv -T -- "$src" "$hypr" && return 0
    mv -T -- "$old" "$hypr"
    return 1
}

links__take_place_link() {
    local new
    new="$(links__config_home)/.hypr-rigger-new"
    ln -sT -- "$1" "$new" || return 1
    links__take_place "$new" "$2" && return 0
    rm -f "$new"
    return 1
}

links__restore_hypr() {
    local cfg hypr pre had_pre=0 text="" old="" noted="" failed
    cfg="$(links__config_home)"
    hypr="$cfg/hypr"
    pre="$cfg/hypr.pre-rig"
    [[ -e "$pre" || -L "$pre" ]] && had_pre=1
    links__link_is_latest && text="$(cat "$(links__was)")"
    [[ -s "$(links__was).old" ]] && old="$(cat "$(links__was).old")"
    [[ -s "$(links__was)" ]] && noted="$(cat "$(links__was)")"
    failed="$(links__short "$hypr"): your config couldn't be put back there"

    if links__hypr_is_ours; then
        if [[ -n "$text" ]]; then
            links__take_place_link "$text" exchange || { LINKS_FAILED+=("$failed"); return 1; }
        elif (( had_pre )); then
            links__take_place "$pre" exchange || { LINKS_FAILED+=("$failed"); return 1; }
        else
            LINKS_HYPR=none
            return 0
        fi
    elif [[ ! -e "$hypr" && ! -L "$hypr" ]]; then
        if [[ -n "$text" ]]; then
            ln -sT -- "$text" "$hypr" || { LINKS_FAILED+=("$failed"); return 1; }
        elif (( had_pre )); then
            mv -T -- "$pre" "$hypr" || { LINKS_FAILED+=("$failed"); return 1; }
        else
            LINKS_HYPR=none
            return 0
        fi
    elif [[ -d "$hypr" && ! -L "$hypr" && ( $had_pre == 1 || -n "$text" ) \
            && ! -e "$hypr/hyprland.lua" && ! -L "$hypr/hyprland.lua" \
            && ! -e "$hypr/hyprland.conf" && ! -L "$hypr/hyprland.conf" ]]; then
        if [[ -n "$text" ]]; then
            links__take_place_link "$text" rename || { LINKS_FAILED+=("$failed"); return 1; }
        else
            links__take_place "$pre" rename || { LINKS_FAILED+=("$failed"); return 1; }
        fi
    elif [[ -L "$hypr" && ( "$(readlink "$hypr")" == "$text" || "$(readlink "$hypr")" == "$old" \
            || "$(readlink "$hypr")" == "$noted" ) ]]; then
        :
    elif (( had_pre )); then
        LINKS_FAILED+=("$(links__short "$hypr") holds a config that isn't rigger's, and the one from before rigger is in $(links__short "$pre"); neither was touched")
        return 1
    else
        links__retire_was
        if [[ -L "$hypr" || -e "$hypr/hyprland.lua" || -e "$hypr/hyprland.conf" ]]; then
            LINKS_HYPR=back
        fi
        return 0
    fi

    LINKS_HYPR=back
    links__retire_was
    if [[ -L "$hypr" ]] && (( had_pre )) && [[ -e "$pre" || -L "$pre" ]]; then
        LINKS_NOTES+=("an older config is in $(links__short "$pre"); it was left there")
    fi
    if [[ -L "$hypr" && ! -e "$hypr" ]]; then
        LINKS_NOTES+=("$(links__short "$hypr") is a link to $(links__short "$(readlink "$hypr")") again, but nothing is there now")
    fi
    return 0
}

links_returning() {
    local cfg hypr pre had_pre=0 text=""
    cfg="$(links__config_home)"
    hypr="$cfg/hypr"
    pre="$cfg/hypr.pre-rig"
    if [[ -e "$pre" || -L "$pre" ]] && ! links__hypr_is_ours "$pre"; then had_pre=1; fi
    if [[ -s "$(links__was)" ]] && { [[ -e "$(links__was).newer" ]] || (( ! had_pre )); }; then
        text="$(cat "$(links__was)")"
        [[ "$text" == /* ]] || text="$cfg/$text"
    fi
    if links__hypr_is_ours || [[ ! -e "$hypr" && ! -L "$hypr" ]] \
        || [[ -d "$hypr" && ! -L "$hypr" && ( $had_pre == 1 || -n "$text" ) \
            && ! -e "$hypr/hyprland.lua" && ! -L "$hypr/hyprland.lua" \
            && ! -e "$hypr/hyprland.conf" && ! -L "$hypr/hyprland.conf" ]]; then
        if [[ -n "$text" ]]; then printf '%s\n' "$text"
        elif (( had_pre )); then printf '%s\n' "$pre"
        fi
        return 0
    fi
    printf '%s\n' "$hypr"
    return 1
}

links__clean_folder() {
    local dir="$1" hypr link name rig=""
    hypr="$(links__config_home)/hypr"
    [[ -f "$(rigger_state_dir)/active" ]] && rig="$(sed -n 3p "$(rigger_state_dir)/active")"
    if [[ -f "$(links_manifest)" ]]; then
        while IFS= read -r link; do
            [[ "$link" == "$hypr"/* ]] || continue
            name="${link#"$hypr"/}"
            [[ -n "$name" && "$name" != */* && "$name" != hyprland.lua ]] || continue
            if [[ -L "$dir/$name" ]]; then
                [[ -n "$rig" && "$(readlink "$dir/$name")" == "$rig/$name" ]] || continue
            elif [[ -e "$dir/$name" ]]; then
                continue
            fi
            links__take_away "$dir/$name" || true
        done < "$(links_manifest)"
    fi
    if links__hypr_is_ours "$dir"; then
        rm -f "$dir/hyprland.lua" || true
    fi
}

links__clean_old() {
    local cfg dir to
    cfg="$(links__config_home)"
    for dir in "$cfg"/.hypr-rigger-old*; do
        [[ -d "$dir" && ! -L "$dir" ]] || continue
        links__clean_folder "$dir"
        rmdir "$dir" 2>/dev/null && continue
        to="$(links__free_name "$cfg/hypr.leftover")"
        if mv -T -- "$dir" "$to"; then
            LINKS_LEFTOVER+=("$to")
        else
            LINKS_FAILED+=("$(links__short "$dir"): couldn't be renamed to $(links__short "$to")")
            LINKS_UNCLEAN=1
        fi
    done
}

links_release_all() {
    local cfg manifest link backup
    local -a left=()
    cfg="$(links__config_home)"
    manifest="$(links_manifest)"
    LINKS_HYPR=kept LINKS_STAYS=0 LINKS_UNCLEAN=0
    LINKS_LEFTOVER=() LINKS_NOTES=() LINKS_FAILED=()

    links__read
    links__tidy || return 1
    links__restore_hypr || return 1
    (( LINKS_RECORDED || ${#LINKS_LISTED[@]} == 0 )) || links__save "${LINKS_LISTED[@]}" || true

    links__clean_old
    if [[ "$LINKS_HYPR" == none && -d "$cfg/hypr" ]]; then
        links__clean_folder "$cfg/hypr"
        rmdir "$cfg/hypr" 2>/dev/null || LINKS_STAYS=1
    fi

    if [[ -f "$manifest" ]]; then
        for link in "${LINKS_LISTED[@]}"; do
            [[ "$link" == "$cfg/hypr-shared" ]] && continue
            if [[ "$link" == "$cfg/hypr/"* ]]; then
                (( LINKS_UNCLEAN )) && left+=("$link")
                continue
            fi
            links__release "$link" && continue
            left+=("$link")
            backup="$(links__short "$link.pre-rig")"
            if [[ -d "$link" && ! -L "$link" ]]; then
                LINKS_FAILED+=("$(links__short "$link"): a folder is there, and your old one is in $backup")
            elif [[ -L "$link" && -z "${LINKS_OURS[$link]:-}" ]]; then
                LINKS_FAILED+=("$(links__short "$link"): a link rigger didn't make is there, and your old one is in $backup")
            else
                LINKS_FAILED+=("$(links__short "$link"): your old one in $backup couldn't be put back")
            fi
        done

        links__save "${left[@]}" || LINKS_FAILED+=("$(links__short "$manifest"): couldn't be rewritten")
    fi

    (( ${#LINKS_FAILED[@]} == 0 ))
}
