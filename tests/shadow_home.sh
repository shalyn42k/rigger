# shadow_home.sh — a HOME that is the real one, except that hypr-shared is the
# checkout under test.
#
# Not a test of its own: sourced by the ones that load a rig.
#
# A rig's entry point opens the prelude by ABSOLUTE path:
#
#     dofile(os.getenv("HOME") .. "/.config/hypr-shared/rigbinds.lua")
#
# On a developer's machine that resolves to the INSTALLED rigger, which is a
# different checkout than the one being tested. Without the shadow, a test run
# from a worktree reads the prelude it isn't changing and proves nothing.
#
# Everything except hypr-shared is shadowed by SYMLINK rather than copied: a rig
# reads its own files through $HOME, and a sandbox missing them would load half a
# set and look like a rig with missing binds.
#
# XDG_CONFIG_HOME is kept SEPARATE from the shadow rather than left to default to
# $HOME/.config: the shadow's .config/rigger is a symlink to the real one, and a
# test that wrote a remap table there would write into the machine it runs on.
#
# XDG_STATE_HOME is separated for the same reason, and it is not optional. Loading
# a rig reaches contract-binds.lua's remember(), whose applied_file falls back to
# $HOME/.local/state — and .local is one of the symlinks below, pointing straight
# at the real one. Without this line every rig-loading test rewrote the user's real
# ~/.local/state/rigswitch/contract-applied.
#
# Note for anyone extending this: export HOME from INSIDE a script like this one,
# never as a `HOME=... command` prefix on a shell line — a worktree-isolated agent
# session refuses the prefix form.

# shadow_home <dir> <path to the .config/hypr-shared under test>
#
# Builds the shadow under <dir> and exports HOME, XDG_CONFIG_HOME and
# XDG_STATE_HOME.
# Sets RIGS_CONF_COPIED=0 when the machine has no registry to copy, so a caller
# can skip rather than test against an empty one.
shadow_home() {
    local dir="$1" shared="$2" entry base
    mkdir -p "$dir/home/.config" "$dir/xdg/rigger" "$dir/state"

    # Every read of $HOME happens before the export at the bottom.
    for entry in "$HOME"/* "$HOME"/.[!.]*; do
        [[ -e "$entry" ]] || continue
        base="$(basename "$entry")"
        [[ "$base" == ".config" ]] && continue
        ln -sfn "$entry" "$dir/home/$base"
    done
    for entry in "$HOME"/.config/* "$HOME"/.config/.[!.]*; do
        [[ -e "$entry" ]] || continue
        base="$(basename "$entry")"
        [[ "$base" == "hypr-shared" ]] && continue
        ln -sfn "$entry" "$dir/home/.config/$base"
    done
    ln -sfn "$shared" "$dir/home/.config/hypr-shared"

    # The registry has to come along: XDG_CONFIG_HOME moves away from the real
    # ~/.config, and without rigs.conf the tests would run against no rigs at all.
    RIGS_CONF_COPIED=0
    if [[ -f "$HOME/.config/rigger/rigs.conf" ]]; then
        cp "$HOME/.config/rigger/rigs.conf" "$dir/xdg/rigger/rigs.conf"
        RIGS_CONF_COPIED=1
    fi

    # contract.conf is reference data of the same kind as rigs.conf, not the
    # per-rig state a test must not touch: without it, contract.lua falls back to
    # the shipped default — declared empty on purpose — and a rig's contract binds
    # (launcher, shell, ...) silently disappear from the dump along with every
    # action they'd otherwise be recognized as. Copied, same as rigs.conf, so a
    # test reads the same actions it would outside the shadow.
    if [[ -f "$HOME/.config/rigger/contract.conf" ]]; then
        cp "$HOME/.config/rigger/contract.conf" "$dir/xdg/rigger/contract.conf"
    fi

    export HOME="$dir/home"
    export XDG_CONFIG_HOME="$dir/xdg"
    export XDG_STATE_HOME="$dir/state"
}
