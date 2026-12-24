# What a rig hands over to ~/.config, and how it's taken back. Loaded with source,
# after lib/rigs.sh.
#
# Two kinds of places:
#
#   ~/.config/hypr   belongs to rigger. Its hyprland.lua is rigger's entry point,
#                    which loads the active rig; everything else in there is a
#                    symlink into the rig's own hypr directory. That's what lets
#                    rigger take a rig as it is — the rig's paths still resolve
#                    through ~/.config/hypr, and nothing inside it is edited.
#
#   ~/.config/<dir>  everything next to the rig's hypr (kitty, fish, gtk-3.0 …),
#                    linked as a whole while the rig is active.
#
# Nothing is ever deleted: a real directory that was there before the switcher
# moves to <name>.pre-rig and comes back when a rig doesn't take that place. The
# set that was linked last is remembered in a manifest, so a rig that disappears
# from the registry doesn't leave its links behind.

links_manifest() {
    echo "$(rigger_state_dir)/links"
}

links__config_home() {
    echo "${XDG_CONFIG_HOME:-$HOME/.config}"
}

# Rigger's entry point — the file Hyprland runs instead of the rig's own.
#
# The stable install path wins, so a session started before an update still finds
# it; the copy in the repository is the fallback for running from a clone.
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

# Is ~/.config/hypr already rigger's own directory?
links__hypr_is_ours() {
    local cfg link
    cfg="$(links__config_home)"
    link="$cfg/hypr/hyprland.lua"
    [[ -L "$link" ]] || return 1
    [[ "$(readlink -f "$link")" == "$(readlink -f "$(links_entry_target)")" ]]
}

# Every symlink this rig needs, as <target>TAB<link>. Printed before anything is
# created: the plan is what preflight checks and what the manifest remembers.
links_plan() {
    local rig="$1" cfg hypr root name
    cfg="$(links__config_home)"
    hypr="$(rigs_hypr "$rig")" || return 1
    root="$(rigs_root "$rig")" || return 1

    # The rig's hypr, entry by entry — except its own hyprland.lua, whose place in
    # ~/.config/hypr belongs to rigger's entry point.
    while IFS= read -r name; do
        [[ "$name" == "hyprland.lua" ]] && continue
        printf '%s\t%s\n' "$hypr/$name" "$cfg/hypr/$name"
    done < <(ls -1A "$hypr" 2>/dev/null | LC_ALL=C sort)

    # Everything else the rig hands over, as whole directories.
    while IFS= read -r name; do
        printf '%s\t%s\n' "$root/$name" "$cfg/$name"
    done < <(rigs_links "$rig")
}

# Can the whole plan be applied without destroying anything? Checked BEFORE the
# first change: a switch that stops halfway leaves a desktop assembled from two
# rigs, which is worse than a switch that didn't start.
links_preflight() {
    local rig="$1" cfg target link backup hypr rc=0
    cfg="$(links__config_home)"

    # `rigs add` refuses such a rig; a line written by hand or a scanned folder
    # gets here. Only the rig asked for: leaving a broken one has to work.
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
        [[ -L "$link" ]] && continue      # a symlink is ours to replace
        [[ -e "$link" ]] || continue      # free
        backup="$link.pre-rig"
        if [[ -e "$backup" || -L "$backup" ]]; then
            echo "preflight: $link is not a symlink and $backup is already taken" >&2
            rc=1
        fi
    done < <(links_plan "$rig")

    return $rc
}

# Put our symlink in place without destroying what's there.
links__claim() {
    local target="$1" link="$2" backup="$2.pre-rig"
    if [[ -e "$link" && ! -L "$link" ]]; then
        if [[ -e "$backup" || -L "$backup" ]]; then
            echo "links: $link is not a symlink and $backup is already taken; leaving both alone" >&2
            return 1
        fi
        mv "$link" "$backup" || return 1
    fi
    mkdir -p "$(dirname "$link")"
    ln -sfn "$target" "$link"
}

# Take our symlink away and give back whatever was there before the switcher.
links__release() {
    local link="$1" backup="$1.pre-rig"
    [[ -L "$link" ]] && rm -f "$link"
    if [[ ! -e "$link" && ! -L "$link" && -e "$backup" ]]; then
        mv "$backup" "$link"
    fi
    return 0
}

# Lay out one rig: rigger's entry point, the rig's hypr entry by entry, and the
# directories it hands over. Whatever the previous rig had and this one doesn't is
# released first, so nothing from it lingers.
links_apply() {
    local rig="$1" cfg plan target link rc=0
    cfg="$(links__config_home)"

    links_preflight "$rig" || return 1
    plan="$(links_plan "$rig")" || return 1

    # ~/.config/hypr becomes rigger's own directory. It used to be a symlink to
    # the active rig; now the rig is reached through the entry point instead.
    #
    # A symlink can't be moved to a backup directory the way a real one can, so
    # where it pointed is written down instead — otherwise uninstall would have
    # nothing to put back, and the previous setup would be gone for good.
    if [[ -L "$cfg/hypr" ]]; then
        mkdir -p "$(rigger_state_dir)"
        readlink "$cfg/hypr" > "$(rigger_state_dir)/hypr-was-symlink"
        rm -f "$cfg/hypr"
    elif [[ -d "$cfg/hypr" ]] && ! links__hypr_is_ours; then
        mv "$cfg/hypr" "$cfg/hypr.pre-rig" || return 1
    fi
    mkdir -p "$cfg/hypr"
    ln -sfn "$(links_entry_target)" "$cfg/hypr/hyprland.lua"

    local -A wanted=()
    while IFS=$'\t' read -r target link; do
        [[ -n "$link" ]] && wanted["$link"]=1
    done <<<"$plan"

    if [[ -f "$(links_manifest)" ]]; then
        while IFS= read -r link; do
            [[ -n "$link" ]] || continue
            [[ -n "${wanted[$link]:-}" ]] && continue
            [[ "$link" == "$cfg/hypr/hyprland.lua" ]] && continue
            links__release "$link"
        done < "$(links_manifest)"
    fi

    while IFS=$'\t' read -r target link; do
        [[ -n "$link" ]] || continue
        links__claim "$target" "$link" || rc=1
    done <<<"$plan"

    mkdir -p "$(rigger_state_dir)"
    {
        echo "$cfg/hypr/hyprland.lua"
        while IFS=$'\t' read -r target link; do
            [[ -n "$link" ]] && echo "$link"
        done <<<"$plan"
    } > "$(links_manifest)"

    return $rc
}

# Take everything back: every link from the manifest, rigger's entry point, and
# ~/.config/hypr itself if nothing else is left in it.
links_release_all() {
    local cfg link
    cfg="$(links__config_home)"

    if [[ -f "$(links_manifest)" ]]; then
        while IFS= read -r link; do
            [[ -n "$link" ]] || continue
            [[ "$link" == "$cfg/hypr/hyprland.lua" ]] && continue
            links__release "$link"
        done < "$(links_manifest)"
        : > "$(links_manifest)"
    fi

    rm -f "$cfg/hypr/hyprland.lua"
    rmdir "$cfg/hypr" 2>/dev/null

    if [[ ! -e "$cfg/hypr" && ! -L "$cfg/hypr" ]]; then
        local was="$(rigger_state_dir)/hypr-was-symlink"
        if [[ -e "$cfg/hypr.pre-rig" ]]; then
            mv "$cfg/hypr.pre-rig" "$cfg/hypr"
        elif [[ -s "$was" ]]; then
            # What was there before rigger was a symlink — the old layout, where
            # ~/.config/hypr pointed straight at the active rig.
            ln -sfn "$(cat "$was")" "$cfg/hypr"
            rm -f "$was"
        fi
    fi
    return 0
}
