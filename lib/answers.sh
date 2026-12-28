
answers__name() { [[ -t 1 ]] || printf '%s\n' "$1"; }

say_added() {
    local name="$1" own="${2:-}" word path
    word="$(shell_word "$name")"
    path="$(rigs_path "$name")" || path=""
    answers__name "$name"
    {
        printf 'added the rig "%s": %s\n' "$name" "$(shell_path "$path")"
        if [[ -z "$own" ]]; then
            check_scan "$name"
            check_say "$name" | sed 's/^/  /'
            echo "  rigger installs no packages; to look again: rigger check $word"
        fi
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

say_other_config() {
    local name="$1" path where="" line
    path="$(rigs_path "$name")"
    where="$(rigs__line_of "$name" "$path")" || where=""
    {
        printf 'rigger: this folder is already the rig "%s", with its config in %s.\n' "$name" "$(shell_path "$(rigs_hypr "$name")")"
        line="${where#*:}"
        if [[ -z "$where" || "$line" =~ ^rigs[[:space:]]*= ]]; then
            printf '  To use the other folder, add this line to %s:\n' "$(shell_path "$(rigs_config)")"
        else
            printf '  To use the other folder, put this instead of line %s of %s:\n' "${where%%:*}" "$(shell_path "$(rigs_config)")"
        fi
        printf '    %s = %s/./%s\n' "$name" "$path" "$2"
    } >&2
}

say_candidates() {
    local path="$1" name="${2:-}" found folder old n=0
    found="$(rigs__candidates "$path")"
    [[ -n "$found" ]] || return 1
    old="$(rigs__lua "$path" "" 'if require("rigreg").has_old_config(os.getenv("RIGS_ARG1")) then print("old") end')" || old=""
    {
        printf "rigger: no Hyprland config where rigger looks for one in %s\n" "$(shell_path "$path")"
        echo "  (hypr/hyprland.lua, three levels down at most, or hyprland.lua at the top). Nothing was added."
        [[ -z "$old" ]] || echo "  It has a config in the old hyprland.conf format, which Hyprland 0.57 and later no longer read."
        echo "  Not every hyprland.lua is a desktop: one may belong to a lock or login screen."
        echo "  If one of these is, add the rig with it:"
        while IFS= read -r folder; do
            (( ++n <= 20 )) || { echo "    and more"; break; }
            [[ "$folder" != -* ]] || folder="./$folder"
            printf '    rigger rigs add %s%s --config %s\n' "$(shell_path "$path")" "${name:+ $(shell_word "$name")}" "$(shell_word "$folder")"
        done <<< "$found"
    } >&2
}

say_known() {
    answers__name "$1"
    printf 'this is already the rig "%s"; nothing was added\n' "$1" >&2
}

say_renamed() {
    printf '"%s" is called "%s" now; its folder and its settings are the same\n' "$1" "$2" >&2
}

say_removed() {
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

say_is_on() {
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

shared_keys() {
    env RIGGER_ROOT="$RIGGER" lua -e '
        package.path = os.getenv("RIGGER_ROOT") .. "/.config/hypr-shared/?.lua;" .. package.path
        local ok, entries = pcall(require("contract").read)
        local keys = {}
        for _, e in ipairs(ok and entries or {}) do keys[#keys + 1] = e.keys end
        print(table.concat(keys, ", "))
    ' 2>/dev/null || true
}

say_shared_keys() {
    local keys
    rig_file "$1" actions >/dev/null && return 0
    keys="$(shared_keys)"
    [[ -n "$keys" ]] || return 0
    echo "  your shared keys do nothing in this rig, it has no actions for them: $keys"
    echo "    SUPER + SHIFT + D and SUPER + SHIFT + B work in every rig"
    echo "    to make the others work, put your scripts in $(shell_path "$RIGGER_CONFIG/rigs/$1/actions")"
    echo "    a keyboard layout and new keys for every rig go to $(shell_path "$CONFIG_HOME/hypr-local/hyprland.lua")"
}

say_undeclared() {
    local path file readme=""
    path="$(rigs_path "$1")" || path=""
    printf "%s doesn't say what it needs, so rigger can't tell whether anything is missing\n" "$1"
    for file in "$path"/[Rr][Ee][Aa][Dd][Mm][Ee]* "$path"/.github/[Rr][Ee][Aa][Dd][Mm][Ee]*; do
        [[ -f "$file" ]] && { readme="$file"; break; }
    done
    if [[ -n "$readme" ]]; then
        printf '  its author may say it in %s\n' "$(shell_path "$readme")"
        echo "  install the packages it names, but don't let its installer copy configs while rigger is on:"
        echo "  it would write over rigger's own files"
    else
        echo "  and there is no README in its folder"
    fi
}
