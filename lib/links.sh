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
# from the registry doesn't leave its links behind. Next to it, links.to says
# where each was pointed: a link is rigger's only while it still says that.

links_manifest() {
    echo "$(rigger_state_dir)/links"
}

# The record: <link>TAB<target> lines, several per link allowed.
links__record() {
    echo "$(rigger_state_dir)/links.to"
}

# The manifest's last line when it has a record. An older rigger takes it for a
# path that isn't there and drops it when it rewrites the manifest, so after a
# rollback the record is known to be stale.
LINKS_MARKER="# links.to"

# State files are whole or old: written beside the file and renamed over it, so
# a full disk leaves the one that was there. No fsync.
state_new() {  # <file>: stdin to <file>.new
    { cat > "$1.new"; } 2>/dev/null && return 0
    rm -f -- "$1.new"
    return 1
}

state_put() {  # <file>: stdin to <file>
    state_new "$1" || return 1
    mv -T -- "$1.new" "$1" && return 0
    rm -f -- "$1.new"
    return 1
}

links__unwritable() {
    echo "links: the state folder can't be written: $(rigger_state_dir)" >&2
}

# What the manifest and the record said, and what was on disk, before this run
# wrote anything:
#   LINKS_LISTED      the paths in the manifest
#   LINKS_RECORDED    1: the manifest has a record
#   LINKS_TO[link]    the targets recorded for it, a line each
#   LINKS_OURS[link]  set: it is a link rigger made and nobody has changed
LINKS_LISTED=()
LINKS_RECORDED=0
declare -gA LINKS_TO=() LINKS_OURS=()

links__note() {  # <link> <target>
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
        # No record (an older rigger, or a rollback): listed is all there is to
        # go by, and what the link says now goes into the record. Never guessed
        # from the registry: a user's own link may point into a rig's folder.
        (( LINKS_RECORDED )) || links__note "$link" "$now"
        if [[ $'\n'"${LINKS_TO[$link]:-}" == *$'\n'"$now"$'\n'* ]]; then LINKS_OURS["$link"]=1; fi
    done
    return 0
}

# The record and then the manifest for these paths, each whole.
links__save() {  # <path>...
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

# Is this folder (~/.config/hypr if none is given) rigger's own: a real directory
# whose hyprland.lua links to the entry point? A link ending in
# hypr-shared/entry.lua counts even when it leads nowhere: the repository it was
# made from may have moved.
links__hypr_is_ours() {
    local dir="${1:-$(links__config_home)/hypr}" link
    link="$dir/hyprland.lua"
    [[ -d "$dir" && ! -L "$dir" && -L "$link" ]] || return 1
    [[ "$(readlink "$link")" == */hypr-shared/entry.lua ]] && return 0
    [[ "$(readlink -f "$link")" == "$(readlink -f "$(links_entry_target)")" ]]
}

# Where the link that ~/.config/hypr used to be is written down.
links__was() {
    echo "$(rigger_state_dir)/hypr-was-symlink"
}

# Is that link what the user ran last, rather than a hypr.pre-rig? With both
# there, only when install noted that the folder was there first: versions before
# that note kept the record even after a later install took a folder.
links__link_is_latest() {
    local was pre
    was="$(links__was)"
    pre="$(links__config_home)/hypr.pre-rig"
    [[ -s "$was" ]] || return 1
    [[ -e "$was.newer" ]] || [[ ! -e "$pre" && ! -L "$pre" ]]
}

# Set that record aside once it no longer speaks of the latest install.
links__retire_was() {
    local was
    was="$(links__was)"
    # The note goes last: cut off in between, the record must not lose it.
    if [[ -e "$was" ]]; then mv -f -T -- "$was" "$was.old" || return 1; fi
    rm -f -- "$was.newer"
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
        [[ -L "$link" ]] && continue      # ours, or kept aside if there is room
        [[ -e "$link" ]] || continue      # free
        backup="$link.pre-rig"
        if [[ -e "$backup" || -L "$backup" ]]; then
            echo "preflight: $link is not a symlink and $backup is already taken" >&2
            rc=1
        fi
    done < <(links_plan "$rig")

    return $rc
}

# Put our symlink in place without destroying what's there. 2: the user's own
# link already says exactly this, so it is left as it is and stays theirs.
links__claim() {
    local target="$1" link="$2" backup="$2.pre-rig"
    if [[ ( -e "$link" || -L "$link" ) && -z "${LINKS_OURS[$link]:-}" ]]; then
        [[ -L "$link" && "$(readlink "$link")" == "$target" ]] && return 2
        # The user's (stow makes links): kept like a folder.
        if [[ ! -e "$backup" && ! -L "$backup" ]]; then
            mv -T -- "$link" "$backup" || return 1
        elif [[ -L "$link" ]]; then
            # With the place taken the switch goes on, and the one thing lost is said.
            echo "links: $link was a link to $(readlink "$link"); replaced, because $backup is already taken" >&2
        else
            echo "links: $link is not a symlink and $backup is already taken; leaving both alone" >&2
            return 1
        fi
    fi
    mkdir -p "$(dirname "$link")"
    # -T: a link is replaced, never made inside a folder that is in the way.
    ln -sfnT "$target" "$link"
}

# Take whatever link is there away and give back what was there before the
# switcher. Non-zero when that couldn't be given back.
links__take_away() {
    local link="$1" backup="$1.pre-rig"
    if [[ -L "$link" ]]; then
        rm -f "$link" || return 1
    fi
    [[ -e "$backup" || -L "$backup" ]] || return 0
    [[ ! -e "$link" && ! -L "$link" ]] || return 1
    mv -T -- "$backup" "$link"
}

# The same for a listed path, where only rigger's own link is taken away.
links__release() {
    if [[ -L "$1" && -z "${LINKS_OURS[$1]:-}" ]]; then
        [[ ! -e "$1.pre-rig" && ! -L "$1.pre-rig" ]]
        return
    fi
    links__take_away "$1"
}

# rigger's folder, built beside its place, so that it arrives whole.
links__build_hypr() {  # <folder> <entry point>
    # An uninstall cut off leaves a link under this name.
    [[ ! -L "$1" ]] || rm -f -- "$1" || return 1
    mkdir -p "$1" && ln -sfnT -- "$2" "$1/hyprland.lua"
}

# Lay out one rig: rigger's entry point, the rig's hypr entry by entry, and the
# directories it hands over. Whatever the previous rig had and this one doesn't is
# released first, so nothing from it lingers.
#
# Written down first, then done: the record and the manifest cover both the old
# links and the new ones before anything under ~/.config is touched, so a run cut
# off anywhere still knows its own links, and a full disk changes nothing.
links_apply() {
    local rig="$1" cfg plan target link entry was new rc=0 claimed
    cfg="$(links__config_home)"
    new="$cfg/.hypr-rigger-new"   # the folder that is about to take a link's place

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

    # ~/.config/hypr becomes rigger's own directory. It used to be a symlink to
    # the active rig; now the rig is reached through the entry point instead.
    #
    # A symlink can't be moved to a backup directory the way a real one can, so
    # where it pointed is written down instead — otherwise uninstall would have
    # nothing to put back, and the previous setup would be gone for good.
    if [[ -L "$cfg/hypr" ]]; then
        was="$(readlink "$cfg/hypr")" || return 1
        state_put "$(links__was)" <<<"$was" || { links__unwritable; return 1; }
        if [[ -e "$cfg/hypr.pre-rig" || -L "$cfg/hypr.pre-rig" ]]; then
            : > "$(links__was).newer" || return 1
        else
            rm -f -- "$(links__was).newer"
        fi
        # The folder is ready before the link goes: cut off in between, "hypr is
        # missing and .hypr-rigger-new is there" says the record is still good.
        links__build_hypr "$new" "$entry" || return 1
        rm -f "$cfg/hypr" || return 1
        mv -T -- "$new" "$cfg/hypr" || return 1
    elif [[ -d "$cfg/hypr" ]]; then
        if ! links__hypr_is_ours; then
            mv -T -- "$cfg/hypr" "$cfg/hypr.pre-rig" || return 1
            links__retire_was || return 1
        fi
    elif [[ -d "$new" || -L "$new" ]]; then
        # A run cut off with the link gone (this one's, or an uninstall's): the
        # record stays.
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
        # Up to 0.5.0 a rig's own hypr-shared was linked and listed. The entry
        # point is reached through that name: never taken away here.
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

    # What is linked now, and what couldn't be taken or given back. Should this
    # write fail, the wider one from above stays, which is safe.
    links__save "${final[@]}" "${left[@]}" || true

    return $rc
}

# ── uninstall ──────────────────────────────────────────────────────────────
# Every move here is a rename inside one folder, and nothing with content is
# deleted: only symlinks are removed, and only empty folders. It can be cut off
# anywhere and run again. Nothing relies on set -e.

# A path as a person writes it.
links__short() {
    local path="$1"
    [[ "$path" == "$HOME"/* ]] && path="~${path#"$HOME"}"
    printf '%s' "$path"
}

# <path>, or <path>-2, -3 …: the first name nothing has.
links__free_name() {
    local name="$1" n=2
    while [[ -e "$name" || -L "$name" ]]; do
        name="$1-$n"; n=$((n + 1))
    done
    echo "$name"
}

# Move <path> to a free name of the kind rigger cleans up.
links__set_aside() {
    local old
    old="$(links__free_name "$(links__config_home)/.hypr-rigger-old")"
    mv -T -- "$1" "$old" && return 0
    LINKS_FAILED+=("$(links__short "$1"): couldn't be renamed to $(links__short "$old")")
    return 1
}

# What a cut-off run or a moved repository may have left beside ~/.config/hypr.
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

# Put <source> where the folder ~/.config/hypr is, and set that folder aside.
# With "exchange" the two swap places in one step, so Hyprland never finds
# nothing there; without it (or where mv or the filesystem can't) two renames.
links__take_place() {  # <source> <exchange|rename>
    local src="$1" hypr old
    hypr="$(links__config_home)/hypr"
    if [[ "$2" == exchange ]] && mv --exchange -T -- "$src" "$hypr" 2>/dev/null; then
        # The config is in place; a folder left under <source> is reported.
        links__set_aside "$src" || LINKS_UNCLEAN=1
        return 0
    fi
    old="$(links__free_name "$(links__config_home)/.hypr-rigger-old")"
    mv -T -- "$hypr" "$old" || return 1
    mv -T -- "$src" "$hypr" && return 0
    mv -T -- "$old" "$hypr"
    return 1
}

# The same for the link ~/.config/hypr used to be.
links__take_place_link() {  # <link text> <exchange|rename>
    local new
    new="$(links__config_home)/.hypr-rigger-new"
    ln -sT -- "$1" "$new" || return 1
    links__take_place "$new" "$2" && return 0
    rm -f "$new"
    return 1
}

# Step 1: put the user's ~/.config/hypr back. Sets LINKS_HYPR to back (it is the
# user's config), none (there was none before rigger) or kept (nothing to say).
# Non-zero: it could not be done, and nothing else may be touched.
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

    # A link the last install took is what the user ran last: it wins over an
    # older hypr.pre-rig.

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
        # A folder with no config in it, while the user's is elsewhere. Two
        # renames, not an exchange: cut off after an exchange, this folder would
        # sit in hypr.pre-rig and pass for the user's config.
        if [[ -n "$text" ]]; then
            links__take_place_link "$text" rename || { LINKS_FAILED+=("$failed"); return 1; }
        else
            links__take_place "$pre" rename || { LINKS_FAILED+=("$failed"); return 1; }
        fi
    elif [[ -L "$hypr" && ( "$(readlink "$hypr")" == "$text" || "$(readlink "$hypr")" == "$old" \
            || "$(readlink "$hypr")" == "$noted" ) ]]; then
        # An earlier run put the link back already, or a switch was cut off with
        # the link noted down and not yet removed.
        :
    elif (( had_pre )); then
        LINKS_FAILED+=("$(links__short "$hypr") holds a config that isn't rigger's, and the one from before rigger is in $(links__short "$pre"); neither was touched")
        return 1
    else
        # The user's own already; a record of an older link says nothing now.
        links__retire_was
        if [[ -L "$hypr" || -e "$hypr/hyprland.lua" || -e "$hypr/hyprland.conf" ]]; then
            LINKS_HYPR=back
        fi
        return 0
    fi

    LINKS_HYPR=back
    links__retire_was   # what it says is true again
    if [[ -L "$hypr" ]] && (( had_pre )) && [[ -e "$pre" || -L "$pre" ]]; then
        LINKS_NOTES+=("an older config is in $(links__short "$pre"); it was left there")
    fi
    if [[ -L "$hypr" && ! -e "$hypr" ]]; then
        LINKS_NOTES+=("$(links__short "$hypr") is a link to $(links__short "$(readlink "$hypr")") again, but nothing is there now")
    fi
    return 0
}

# Which config links__restore_hypr would leave in ~/.config/hypr: its folder on
# stdout, nothing when there is none. Only reads, and has the same branches in the
# same order; change one, change the other. Exit 1: it is there already, from an
# earlier run or because it never left.
links_returning() {
    local cfg hypr pre had_pre=0 text=""
    cfg="$(links__config_home)"
    hypr="$cfg/hypr"
    pre="$cfg/hypr.pre-rig"
    # links__tidy takes a hypr.pre-rig that is rigger's own folder away first.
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

# Step 2: take rigger's things out of a folder that was (or is) rigger's: the
# links it made into the rig, then the entry point. A link is rigger's only while
# it still says what rigger wrote; anything else stays.
links__clean_folder() {  # <folder>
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
            links__take_away "$dir/$name" || true   # what stays is kept with the folder
        done < "$(links_manifest)"
    fi
    if links__hypr_is_ours "$dir"; then
        rm -f "$dir/hyprland.lua" || true         # and then the folder isn't empty
    fi
}

# Every folder set aside: emptied ones go, the rest become hypr.leftover.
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

# Take everything back, the config first. For the caller to report:
#   LINKS_HYPR      back, none or kept (see links__restore_hypr)
#   LINKS_STAYS     1: ~/.config/hypr stays, with files rigger didn't make
#   LINKS_LEFTOVER  folders that now hold such files
#   LINKS_NOTES     things to say
#   LINKS_FAILED    what is not done; then this returns 1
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
    # An older rigger's manifest: record what its links say before any of them
    # goes, so that a run cut off can't take the user's for rigger's next time.
    # With no room for that, taking everything back still goes on.
    (( LINKS_RECORDED || ${#LINKS_LISTED[@]} == 0 )) || links__save "${LINKS_LISTED[@]}" || true

    links__clean_old
    if [[ "$LINKS_HYPR" == none && -d "$cfg/hypr" ]]; then
        # Nothing to put there: rigger's folder is emptied where it is.
        links__clean_folder "$cfg/hypr"
        rmdir "$cfg/hypr" 2>/dev/null || LINKS_STAYS=1
    fi

    if [[ -f "$manifest" ]]; then
        for link in "${LINKS_LISTED[@]}"; do
            # The entry point is reached through it: the caller takes it last.
            [[ "$link" == "$cfg/hypr-shared" ]] && continue
            if [[ "$link" == "$cfg/hypr/"* ]]; then
                # Still needed if a folder of rigger's couldn't be cleaned.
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
