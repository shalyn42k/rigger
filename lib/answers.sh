# What rigger says after a registry command: what happened, and what to do next.
# Loaded with source, by bin/rigger.
#
# The text is for a person and always goes to stderr. The bare name of the rig
# goes to stdout for the programs that read it (install.sh, the tests, a script
# of yours), and is left out in a terminal, where it would only be a stray word.

answers__name() { [[ -t 1 ]] || printf '%s\n' "$1"; }

# A rig that was just put on the list. For the user's own config there is nothing
# to look up: it runs here already. install.sh sets RIGGER_INSTALLING: it does the
# next steps itself, so they are left out.
say_added() {  # <name> [own]
    local name="$1" own="${2:-}" word path
    word="$(shell_word "$name")"
    path="$(rigs_path "$name")" || path=""
    answers__name "$name"
    {
        printf 'added the rig "%s": %s\n' "$name" "$(shell_path "$path")"
        [[ -n "$own" ]] || echo "  see what it needs first, rigger installs no packages: rigger check $word"
        if [[ -n "${RIGGER_INSTALLING:-}" ]]; then
            :
        elif links__hypr_is_ours; then
            echo "  switch to it: rigger switch $word, or SUPER + SHIFT + D"
        else
            echo "  rigger isn't switched on yet; when your rigs are added: rigger install"
        fi
        say_shared_keys "$name"
    } >&2
}

# A folder that is on the list already.
say_known() {  # <name>
    answers__name "$1"
    printf 'this is already the rig "%s"; nothing was added\n' "$1" >&2
}

say_renamed() {  # <old> <new>
    printf '"%s" is called "%s" now; its folder and its settings are the same\n' "$1" "$2" >&2
}

# The line is gone from rigs.conf. Nothing on the disk is: say what stays, where.
say_removed() {  # <name> <the rig's folder>
    local name="$1" path="$2" settings="$RIGGER_CONFIG/rigs/$1"
    answers__name "$name"
    {
        printf 'took "%s" off the list\n' "$name"
        if [[ ! -d "$path" ]]; then
            printf "  its folder isn't there: %s\n" "$(shell_path "$path")"
        elif [[ -f "$path/.origin" && "$path" -ef "$(adopt_store)/${path##*/}" ]]; then
            printf "  its folder was not touched, it is rigger's copy of your own config: %s\n" "$(shell_path "$path")"
            echo "  if you changed anything there, those changes are only in that copy"
        else
            printf '  its folder was not touched: %s\n' "$(shell_path "$path")"
        fi
        [[ ! -d "$settings" ]] \
            || printf '  its settings in rigger stay, and count again if you add it back: %s\n' "$(shell_path "$settings")"
    } >&2
}

# Why a rig can't be taken off the list: it is on.
say_is_on() {  # <name>
    local name="$1" other
    {
        printf 'rigger: "%s" is on now, so it stays on the list.\n' "$name"
        other="$(rigs_names | NAME="$name" awk '$0 != ENVIRON["NAME"] && !n++')"
        if [[ -n "$other" ]]; then
            echo "  Switch to another rig first, then remove this one: rigger switch $(shell_word "$other")"
        else
            echo "  It is the only rig. Add another and switch to it, or take rigger away: rigger uninstall"
        fi
    } >&2
}

# The combos of the user's own contract.conf, "A, B, C". Empty without one: it
# ships empty, and most people never write it.
shared_keys() {
    env RIGGER_ROOT="$RIGGER" lua -e '
        package.path = os.getenv("RIGGER_ROOT") .. "/.config/hypr-shared/?.lua;" .. package.path
        local ok, entries = pcall(require("contract").read)
        local keys = {}
        for _, e in ipairs(ok and entries or {}) do keys[#keys + 1] = e.keys end
        print(table.concat(keys, ", "))
    ' 2>/dev/null || true
}

# A rig with no actions/ has nothing to run for the shared keys, and they are
# taken from the rig all the same. Nothing is said when there are no shared keys.
say_shared_keys() {  # <name>
    local keys
    rig_file "$1" actions >/dev/null && return 0
    keys="$(shared_keys)"
    [[ -n "$keys" ]] || return 0
    echo "  your shared keys do nothing in this rig, it has no actions for them: $keys"
    echo "    SUPER + SHIFT + D and SUPER + SHIFT + B work in every rig"
    echo "    to make the others work, put your scripts in $(shell_path "$RIGGER_CONFIG/rigs/$1/actions")"
    echo "    a keyboard layout and new keys for every rig go to $(shell_path "$CONFIG_HOME/hypr-local/hyprland.lua")"
}

# `rigger check` for a rig that declares nothing: rigger can't know, and says so.
say_undeclared() {  # <name>
    local path file readme=""
    path="$(rigs_path "$1")" || path=""
    printf "%s doesn't say what it needs, so rigger can't tell whether anything is missing\n" "$1"
    for file in "$path"/[Rr][Ee][Aa][Dd][Mm][Ee]* "$path"/.github/[Rr][Ee][Aa][Dd][Mm][Ee]*; do
        [[ -f "$file" ]] && { readme="$file"; break; }
    done
    if [[ -n "$readme" ]]; then
        printf '  its author may say it in %s\n' "$(shell_path "$readme")"
        # ~/.config is links while rigger is on, and a copy goes through them.
        echo "  install the packages it names, but don't let its installer copy configs while rigger is on:"
        echo "  it would write over rigger's own files"
    else
        echo "  and there is no README in its folder"
    fi
}
