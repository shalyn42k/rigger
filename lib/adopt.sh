# `rigger rigs add ~/.config/hypr`: the config Hyprland runs now can't be a rig
# where it is, because rigger takes that folder over. So rigger takes a copy
# (or, when ~/.config/hypr is a link, a link to the same folder) and adds that.
# Loaded with source, after lib/rigs.sh and lib/links.sh.
#
# This handles somebody's only copy of their desktop config. The source is only
# ever read: nothing here writes to it, moves it or changes a mode in it.
#
# The store, ${XDG_DATA_HOME:-~/.local/share}/rigger-rigs/<name>/, mode 700:
#   hypr     the copy, or the link
#   .origin  three lines: the source path, the source's fingerprint, and the
#            fingerprint of hypr right after adopting ("link" for both when hypr
#            is a link: that folder is the user's and changes as they work)
# No entry is ever removed; only the .adopt-* temporaries made here are.

ADOPT_TMP=""

adopt_store() {
    local data="${XDG_DATA_HOME:-}"
    # The XDG spec: a relative value is ignored.
    [[ "$data" == /* ]] || data="$HOME/.local/share"
    echo "$data/rigger-rigs"
}

# A path as a person writes it.
adopt__short() {
    local path="$1"
    [[ "$path" == "$HOME"/* ]] && path="~${path#"$HOME"}"
    printf '%s' "$path"
}

# Remove a temporary of ours, and nothing that isn't one. A copy keeps the
# source's modes, so a read-only folder has to be opened first; neither find nor
# rm follows links.
adopt__drop_tmp() {
    local tmp="${1:-}"
    [[ "$tmp" == /*/rigger-rigs/.adopt-?????? && -d "$tmp" && ! -L "$tmp" ]] || return 0
    find "$tmp" -type d -exec chmod u+rwx {} + 2>/dev/null || true
    rm -rf -- "${tmp:?}" 2>/dev/null || true
}

# The copy failed: one sentence, exit 1. The exit trap removes the temporary.
# install.sh knows this message by how it starts.
adopt__fail() {
    printf "rigger: couldn't copy your config: %s.\n" "${1//$'\n'/ }" >&2
    exit 1
}

# This folder can't be adopted at all: exit 3, as for any refused running config.
adopt__refuse() {
    printf 'rigger: %s: %s\n' "$(adopt__short "$1")" "$2" >&2
    exit 3
}

# The first thing in a folder that is no file, folder or link: reading one (a
# fifo, a socket) can block for ever.
adopt__special() {
    (cd -- "$1" && find . ! -type f ! -type d ! -type l -print -quit) 2>/dev/null
}

# sha256 over every entry: type and mode, path, content or link target. Paths
# are NUL-separated, so any name is safe. Links inside are not followed.
adopt_fingerprint() {
    [[ -z "$(adopt__special "$1")" ]] || return 1
    (
        set -o pipefail
        cd -- "$1" || exit 1
        {
            find . -print0 | LC_ALL=C sort -z | xargs -0 -r stat --printf='%f %n\0' -- || exit 1
            find . -type l -print0 | LC_ALL=C sort -z | xargs -0 -r readlink -z -- || exit 1
            find . -type f -print0 | LC_ALL=C sort -z | xargs -0 -r sha256sum -z -- || exit 1
        } | sha256sum | cut -d' ' -f1
    ) 2>/dev/null
}

# Does a relative link target, followed from a folder <depth> levels below the
# source, stay below the source the whole way?
adopt__stays() {
    local depth="$2" part
    local -a parts
    IFS=/ read -r -d '' -a parts < <(printf '%s\0' "$1")
    for part in "${parts[@]}"; do
        case "$part" in
            ""|.) ;;
            ..)   (( --depth >= 0 )) || return 1 ;;
            *)    depth=$((depth + 1)) ;;
        esac
    done
    return 0
}

# What one link of the source has to be in the copy. Sets ADOPT_NEW (empty: leave
# it as it is); fails when the link is dangling.
adopt__link() {  # <source> <path of the link inside it>
    local src="$1" rel="$2" link="$1/$2" target dir lex inside="" found=0 root real slashes cfg
    ADOPT_NEW=""
    IFS= read -r -d '' target < <(readlink -z -- "$link")
    dir="${link%/*}"
    if [[ "$target" != /* ]]; then
        slashes="${rel//[^\/]/}"
        if adopt__stays "$target" "${#slashes}"; then
            [[ -e "$link" ]]
            return
        fi
        IFS= read -r -d '' lex < <(realpath -z -m -s -- "$dir/$target")
        # ".." after a link means something else to the kernel than on paper.
        if [[ -e "$link" && ! "$lex" -ef "$link" ]]; then
            IFS= read -r -d '' lex < <(realpath -z -m -- "$dir/$target")
        fi
    else
        IFS= read -r -d '' lex < <(realpath -z -m -s -- "$target")
    fi

    # Into the source folder, or into ~/.config/hypr under any spelling?
    cfg="$(links__config_home)"
    for root in "$src" "$(readlink -f -- "$src")" "$cfg/hypr" "$(readlink -m -- "$cfg")/hypr"; do
        if [[ "$lex" == "$root" || "$lex" == "$root"/* ]]; then
            inside="${lex#"$root"}"; inside="${inside#/}"; found=1
            break
        fi
    done
    # Or does it arrive there by another way round?
    if (( ! found )) && [[ -e "$link" ]]; then
        real="$(readlink -f -- "$link")"
        root="$(readlink -f -- "$src")"
        if [[ "$real" == "$root" || "$real" == "$root"/* ]]; then
            inside="${real#"$root"}"; inside="${inside#/}"; found=1
        fi
    fi

    if (( found )); then
        # Checked against the source: after install ~/.config/hypr is not it.
        [[ -e "$src/$inside" ]] || return 1
        IFS= read -r -d '' ADOPT_NEW < <(realpath -z -m -s --relative-to="$dir" -- "$src/$inside")
    else
        [[ -e "$link" ]] || return 1
        [[ "$target" == /* ]] || ADOPT_NEW="$lex"
    fi
    return 0
}

# Fails on the first dangling link of the source, before anything is copied.
adopt__check_links() {
    local src="$1" rel
    while IFS= read -r -d '' rel; do
        adopt__link "$src" "$rel" \
            || adopt__fail "$(adopt__short "$src/$rel") is a link to nothing; fix or remove it and run it again"
    done < <(cd -- "$src" && find . -type l -printf '%P\0')
}

# Point the copy's links where the source's ones led.
adopt__fix_links() {
    local src="$1" copy="$2" rel dir mode
    while IFS= read -r -d '' rel; do
        adopt__link "$src" "$rel" || return 1
        [[ -n "$ADOPT_NEW" ]] || continue
        dir="$copy/$rel"; dir="${dir%/*}"
        mode="$(stat -c %a -- "$dir")" || return 1
        chmod u+w -- "$dir" || return 1
        ln -sfn -- "$ADOPT_NEW" "$copy/$rel" || return 1
        chmod "$mode" -- "$dir" || return 1
    done < <(cd -- "$src" && find . -type l -printf '%P\0')
}

# Every name a new rig must not take: the rigs there are (scanned ones too), and
# every "<name> =" line, also one whose folder is gone.
adopt__taken_names() {
    local conf line key
    rigs_names
    conf="$(rigs_config)"
    [[ -f "$conf" ]] || return 0
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line#"${line%%[![:space:]]*}"}"
        line="$(rigs__strip_comment "$line")"
        [[ "$line" == *=* ]] || continue
        key="${line%%=*}"
        echo "${key%"${key##*[![:space:]]}"}"
    done < "$conf"
}

# The first of my, my-2, my-3 … that is free as a rig name and in the store.
# <own> is a store name that may be used although it is in the store.
adopt__free_name() {
    local store="$1" own="${2:-}" taken name=my n=2
    taken="$(adopt__taken_names)"
    [[ -n "$own" ]] && ! grep -qxF -- "$own" <<< "$taken" && { echo "$own"; return; }
    while grep -qxF -- "$name" <<< "$taken" \
        || [[ "$name" != "$own" && ( -e "$store/$name" || -L "$store/$name" ) ]]; do
        name="my-$n"; n=$((n + 1))
    done
    echo "$name"
}

# The name of the rig that is this store entry, if the registry has one.
adopt__registered() {
    local want name path rest
    want="$(readlink -f -- "$1")"
    while IFS=$'\t' read -r name path rest; do
        if [[ "$(readlink -f -- "$path")" == "$want" ]]; then
            echo "$name"
            return 0
        fi
    done < <(rigs_entries 2>/dev/null)
    return 1
}

adopt__register() {  # <entry folder> <rig name>
    local out
    out="$(RIGS_NAME="$2" rigs__lua "$1" "" "$RIGS_GUARD"'
        local rigreg = require("rigreg")
        local ok, err = pcall(rigreg.add, os.getenv("RIGS_ARG1"), nil, os.getenv("RIGS_NAME"))
        if not ok then refuse(err) end
    ' 2>&1)" || adopt__fail "${out#rigger: }"
}

# Where to edit from now on, then what any added rig is told.
adopt__say() {  # <name> <entry folder>
    if [[ -L "$2/hypr" ]]; then
        printf 'linked to %s; keep editing it there\n' "$(adopt__short "$(readlink -- "$2/hypr")")" >&2
    else
        printf 'copied your config to %s\n' "$(adopt__short "$2/hypr")" >&2
        printf '  from now on edit it there; ~/.config/hypr itself was not changed\n' >&2
    fi
    say_added "$1" own
}

# `rigs add <path>` for a path that goes through ~/.config/hypr. The argument is
# what the user typed, for the refusal message.
adopt_config() {
    local asked="$1" cfg hypr was src="" alt="" kind=""
    cfg="$(links__config_home)"
    hypr="$cfg/hypr"
    was="$(rigger_state_dir)/hypr-was-symlink"

    # Where the user's own config is. Once rigger owns ~/.config/hypr, it is
    # what install kept: where the old link pointed, or hypr.pre-rig.
    if links__hypr_is_ours; then
        if links__link_is_latest; then
            kind="link"; src="$(cat "$was")"
            [[ "$src" == /* ]] || src="$cfg/$src"
            src="$(readlink -m -- "$src")"
        elif [[ -L "$hypr.pre-rig" ]]; then
            kind="link"; src="$(readlink -m -- "$hypr.pre-rig")"
        elif [[ -d "$hypr.pre-rig" ]]; then
            kind="copy"; src="$hypr.pre-rig"; alt="$hypr"
        fi
    elif [[ -L "$hypr" ]]; then
        kind="link"; src="$(readlink -m -- "$hypr")"
    elif [[ -d "$hypr" ]]; then
        kind="copy"; src="$hypr"
    fi
    if [[ -z "$kind" ]]; then
        rigs_own_message "$asked"
        exit 3
    fi
    if [[ ! -f "$src/hyprland.lua" ]]; then
        [[ ! -f "$src/hyprland.conf" ]] || adopt__refuse "$src" \
            "no hyprland.lua in it, only the old hyprland.conf format, which Hyprland 0.57 and later no longer read: port it to lua first"
        adopt__refuse "$src" "no hyprland.lua in it"
    fi
    if rigs_is_entry "$src"; then
        rigs_own_message "$asked"
        exit 3
    fi
    [[ "$src" != *$'\n'* ]] || adopt__fail "its path has a newline in it"

    # That config is a rig already: ~/.config/hypr was a link into its folder.
    local known
    if known="$(rigs_known "$src")"; then
        say_known "$known"
        return 0
    fi

    local store lock left
    store="$(adopt_store)"
    # A store inside the source would be a write into it.
    [[ "$(readlink -m -- "$store")/" != "$(readlink -f -- "$src")/"* ]] \
        || adopt__fail "$(adopt__short "$store") is inside it"
    mkdir -p -- "$store" 2>/dev/null && chmod 700 -- "$store" \
        || adopt__fail "can't create $(adopt__short "$store")"
    exec {lock}> "$store/.lock" && flock "$lock" || adopt__fail "can't lock $(adopt__short "$store")"
    for left in "$store"/.adopt-*; do adopt__drop_tmp "$left"; done
    trap 'adopt__drop_tmp "$ADOPT_TMP"' EXIT

    # A registry that can't be read can't be added to.
    local problem
    problem="$(rigs_entries 2>&1 >/dev/null)" || adopt__fail "$problem"

    local special fp
    if [[ "$kind" == link ]]; then
        fp="link"
    else
        special="$(adopt__special "$src")"
        [[ -z "$special" ]] || adopt__fail "$(adopt__short "$src/${special#./}") is not a file, folder or link"
        fp="$(adopt_fingerprint "$src")" || adopt__fail "can't read all of $(adopt__short "$src")"
    fi

    # Adopted before? The same source with the same content.
    local entry from had name found="" older=""
    for entry in "$store"/*; do
        [[ -f "$entry/.origin" ]] || continue
        { IFS= read -r from && IFS= read -r had; } < "$entry/.origin" || continue
        [[ "$from" == "$src" || ( -n "$alt" && "$from" == "$alt" ) ]] || continue
        if [[ "$had" == "$fp" && -f "$entry/hypr/hyprland.lua" ]]; then
            if name="$(adopt__registered "$entry")"; then
                say_known "$name"
                return 0
            fi
            found="$entry"
        else
            older="$entry"
        fi
    done
    # An earlier add was cut off before its line was written.
    if [[ -n "$found" ]]; then
        name="$(adopt__free_name "$store" "${found##*/}")"
        adopt__register "$found" "$name"
        adopt__say "$name" "$found"
        return 0
    fi

    [[ "$kind" == link ]] || adopt__check_links "$src"

    local tmp after adopted
    tmp="$(mktemp -d "$store/.adopt-XXXXXX")" || adopt__fail "can't write in $(adopt__short "$store")"
    ADOPT_TMP="$tmp"
    if [[ "$kind" == link ]]; then
        ln -s -- "$src" "$tmp/hypr" || adopt__fail "can't write in $(adopt__short "$store")"
        adopted="$fp"
    else
        # Not inside $(…): cp is this process's own child.
        cp -a -- "$src" "$tmp/hypr" 2> "$tmp/cp.err" \
            || adopt__fail "cp failed: $(head -n 1 "$tmp/cp.err")"
        rm -f -- "${tmp:?}/cp.err"
        after="$(adopt_fingerprint "$tmp/hypr")" || after=""
        [[ "$after" == "$fp" && "$(adopt_fingerprint "$src")" == "$fp" ]] \
            || adopt__fail "it changed while being copied, run it again"
        adopt__fix_links "$src" "$tmp/hypr" || adopt__fail "can't rewrite the links in the copy"
        adopted="$(adopt_fingerprint "$tmp/hypr")" || adopt__fail "can't read the copy"
    fi
    ! rigs_is_riggers_own "$tmp/hypr" || adopt__fail "its hyprland.lua leads back into ~/.config/hypr"

    name="$(adopt__free_name "$store")"
    printf '%s\n%s\n%s\n' "$src" "$fp" "$adopted" > "$tmp/.origin" \
        || adopt__fail "can't write in $(adopt__short "$store")"
    [[ ! -e "$store/$name" && ! -L "$store/$name" ]] && mv -T -- "$tmp" "$store/$name" 2>/dev/null \
        || adopt__fail "can't move the copy to $(adopt__short "$store/$name")"
    ADOPT_TMP=""
    adopt__register "$store/$name" "$name"
    adopt__say "$name" "$store/$name"
    [[ -z "$older" ]] \
        || printf 'the older copy at %s stays\n' "$(adopt__short "$older/hypr")" >&2
}

# For uninstall: every store entry, and whether it was edited since adopting.
# Only reads, and never fails.
adopt_report() {
    local store entry from had adopted said=0
    store="$(adopt_store)"
    for entry in "$store"/*; do
        [[ -f "$entry/.origin" && -d "$entry/hypr" ]] || continue
        (( said )) || echo "  your adopted configs, kept:"
        said=1
        if [[ -L "$entry/hypr" ]]; then
            printf '    %s (a link to %s)\n' "$(adopt__short "$entry/hypr")" \
                "$(adopt__short "$(readlink -- "$entry/hypr")")"
            continue
        fi
        printf '    %s\n' "$(adopt__short "$entry/hypr")"
        adopted=""
        { IFS= read -r from; IFS= read -r had; IFS= read -r adopted; } < "$entry/.origin" || true
        if [[ "$(adopt_fingerprint "$entry/hypr")" != "$adopted" ]]; then
            echo "      you changed it since; those changes are only there"
        fi
    done
    return 0
}
