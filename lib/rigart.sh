# rigart — how a rig looks: its logo and wallpaper, for the switcher and the
# settings window, and its `palette` file, for the switcher.
#
# A rig downloaded from somewhere has neither rigger's theme/wallpaper script nor
# a logo where rigger used to look, so both are searched for where dotfiles
# repositories usually keep them. What the person picks in the settings window
# wins over anything found, and lives on rigger's side:
#
#   ~/.config/rigger/rigs/<name>/logo.<svg|png>
#   ~/.config/rigger/rigs/<name>/wallpaper.<png|jpg|jpeg|webp>
#
# Nothing here writes into a rig.
#
# Expects lib/rigs.sh to be sourced, and RIGGER_CONFIG and rig_file from bin/rigger.

RIGART_IMAGES="png jpg jpeg webp"

# The first existing file among the arguments.
rigart__first() {
    local f
    for f in "$@"; do
        [[ -f "$f" ]] && { echo "$f"; return 0; }
    done
    return 1
}

# A file in <dir> whose name matches <name> case-insensitively, or nothing.
rigart__in() {
    local dir="$1" want="$2" f
    [[ -d "$dir" ]] || return 1
    for f in "$dir"/* "$dir"/.[!.]*; do
        [[ -f "$f" ]] || continue
        local base="${f##*/}"
        [[ "${base,,}" == "${want,,}" ]] && { echo "$f"; return 0; }
    done
    return 1
}

# The rig's own picture chosen on rigger's side: <kind>.<ext>, any of <exts>.
rigart__chosen() {
    local name="$1" kind="$2" exts="$3" ext
    for ext in $exts; do
        rigart__first "$RIGGER_CONFIG/rigs/$name/$kind.$ext" && return 0
    done
    return 1
}

# rigart_logo <name> [<rig path>] — the path, when the caller already has it,
# saves a registry lookup per rig.
rigart_logo() {
    local name="$1" root="${2:-}" base dir stem ext
    rigart__chosen "$name" logo "svg png" && return 0
    [[ -n "$root" ]] || root="$(rigs_path "$name")" || return 1
    base="$(basename "$root")"

    # svg first everywhere: a logo is drawn small and sharp.
    for ext in svg png; do
        for dir in "$root" "$root/assets" "$root/.github" "$root/.github/assets" \
                   "$root/images" "$root/img" "$root/docs" "$root/assets/logo"; do
            for stem in logo "$name" "$base"; do
                rigart__in "$dir" "$stem.$ext" && return 0
            done
        done
    done

    # A project often names its logo after itself (illogical-impulse.svg).
    # Only a square-ish svg counts: end-4's .github/assets holds a 6885x1824
    # wordmark, unreadable in the switcher's square slot, while the square
    # mark is the icon the dots install under .local/share/icons.
    local found f
    for dir in "$root/.github/assets" "$root/.github" "$root/assets"; do
        [[ -d "$dir" ]] || continue
        found=""
        while IFS= read -r f; do
            rigart__square "$f" && found+="$f"$'\n'
        done < <(find "$dir" -maxdepth 1 -type f -iname '*.svg' 2>/dev/null | LC_ALL=C sort)
        # One square svg there is the logo; several are a guess, so none.
        [[ -n "$found" && "$(grep -c . <<< "$found")" == 1 ]] && { echo "${found%$'\n'}"; return 0; }
    done
    while IFS= read -r f; do
        rigart__square "$f" && { echo "$f"; return 0; }
    done < <(find "$root" -maxdepth 6 \( -name .git -o -name node_modules \) -prune \
                 -o -type f -path '*/.local/share/icons/*.svg' -print 2>/dev/null | LC_ALL=C sort)
    return 1
}

# Whether an svg is roughly square (at most 3:2 either way), read from its
# viewBox or width/height. One we can't read is given the benefit of the doubt.
rigart__square() {
    local head w h
    head="$(head -c 4096 "$1" 2>/dev/null | tr '\n' ' ')"
    if [[ "$head" =~ viewBox=[\"\']([-0-9.e]+)[,[:space:]]+([-0-9.e]+)[,[:space:]]+([0-9.e]+)[,[:space:]]+([0-9.e]+) ]]; then
        w="${BASH_REMATCH[3]}"; h="${BASH_REMATCH[4]}"
    elif [[ "$head" =~ width=[\"\']([0-9.]+)[^\"\']*[\"\'].*height=[\"\']([0-9.]+) ]]; then
        w="${BASH_REMATCH[1]}"; h="${BASH_REMATCH[2]}"
    else
        return 0
    fi
    awk -v w="$w" -v h="$h" 'BEGIN { if (w <= 0 || h <= 0) exit 0; r = w / h; exit !(r <= 1.5 && r >= 1 / 1.5) }'
}

# A path a rig's config names, resolved to where that file is inside the rig.
#
# Configs write ~/.config/hypr/walls/x.png — a path that only exists once the
# rig is active. Inside the rig the same file sits next to its hypr directory.
rigart__resolve() {
    local p="$1" hypr="$2" rest
    p="${p#"${p%%[![:space:]]*}"}"; p="${p%"${p##*[![:space:]]}"}"
    p="${p/#\~/$HOME}"; p="${p//\$HOME/$HOME}"
    if [[ "$p" == */.config/* ]]; then
        rest="${p#*/.config/}"
        rigart__first "$(dirname "$hypr")/$rest" && return 0
    fi
    rigart__first "$p"
}

# The wallpaper hyprpaper.conf names, in either of its formats:
#   wallpaper = <monitor>,<path>      preload = <path>
#   wallpaper { monitor = … ; path = <path> }
rigart__hyprpaper() {
    local hypr="$1" conf line value
    conf="$hypr/hyprpaper.conf"
    [[ -f "$conf" ]] || return 1
    while IFS= read -r line; do
        line="${line%%#*}"
        case "$line" in
            *wallpaper*=*) value="${line#*=}"; value="${value#*,}" ;;
            *preload*=*|*path*=*) value="${line#*=}" ;;
            *) continue ;;
        esac
        rigart__resolve "$value" "$hypr" && return 0
    done < "$conf"
    return 1
}

# Every image under <root>, up to the depth a shell keeps its default wallpaper
# at (dots/.config/quickshell/ii/assets/images/), in a stable order.
rigart__images() {
    local root="$1" ext args=()
    for ext in $RIGART_IMAGES; do args+=(-o -iname "*.$ext"); done
    find "$root" -maxdepth 7 \( -name .git -o -name node_modules \) -prune \
        -o -type f \( "${args[@]:1}" \) -print 2>/dev/null | LC_ALL=C sort
}

# How long a rig's theme/wallpaper may run, in seconds. RIGGER_ART_TIMEOUT
# exists for the tests.
rigart__timeout() {
    local secs="${RIGGER_ART_TIMEOUT:-2}"
    [[ "$secs" =~ ^[1-9][0-9]*$ ]] || secs=2
    echo "$secs"
}

# What the rig's own script prints, or nothing when it fails or is too slow.
# Into a file, not a pipe: a child the script leaves behind would keep a pipe
# open. stdin is /dev/null: the caller is reading the registry from its own.
rigart__ask() {
    local out rc=0
    out="$(mktemp)" || return 1
    # -k: one that ignores SIGTERM is killed a second later.
    timeout -k 1 "$(rigart__timeout)" "$1" < /dev/null > "$out" 2>/dev/null || rc=$?
    (( rc != 0 )) || cat "$out"
    rm -f "$out"
    return "$rc"
}

# rigart_wallpaper <name> [<rig path> <hypr dir>]
rigart_wallpaper() {
    local name="$1" root="${2:-}" hypr="${3:-}" exe p
    rigart__chosen "$name" wallpaper "$RIGART_IMAGES" && return 0
    [[ -n "$root" ]] || root="$(rigs_path "$name")" || return 1

    # The rig's own script, which knows the wallpaper it set last — rigger's
    # copy first, as everywhere else.
    exe="$(rigart__first "$RIGGER_CONFIG/rigs/$name/theme/wallpaper" "$root/theme/wallpaper")"
    if [[ -n "$exe" && -x "$exe" ]]; then
        p="$(rigart__ask "$exe")" && [[ -f "$p" ]] && { echo "$p"; return 0; }
    fi

    [[ -n "$hypr" ]] || hypr="$(rigs__find_hypr "$root")" || hypr=""
    if [[ -n "$hypr" ]]; then
        rigart__hyprpaper "$hypr" && return 0
    fi

    # Then the usual folders, and a file that says what it is.
    # awk, not grep -m1: an early exit SIGPIPEs find, and under bin/rigger's
    # pipefail the match would be thrown away.
    p="$(rigart__images "$root" | awk '!f && tolower($0) ~ /\/(wallpapers?|walls|backgrounds?)\/[^\/]+$/ { print; f = 1 }')"
    [[ -n "$p" ]] && { echo "$p"; return 0; }
    p="$(rigart__images "$root" | awk '!f && tolower($0) ~ /\/[^\/]*wallpaper[^\/]*\.[a-z]+$/ { print; f = 1 }')"
    [[ -n "$p" ]] && { echo "$p"; return 0; }
    # bg_dark.jpg, background.png — a dark one first, since the switcher is dark.
    p="$(rigart__images "$root" | awk '
        { n = tolower($0) }
        n ~ /\/(bg|background)[^\/]*\.[a-z]+$/ { if (n ~ /dark/ && !d) d = $0; else if (!a) a = $0 }
        END { if (d) print d; else if (a) print a }')"
    [[ -n "$p" ]] && { echo "$p"; return 0; }
    return 1
}

# rigart_palette <name> <rig path> — what the rig's `palette` file says, into
# RIGART_PALETTE (a readable file, absolute) and RIGART_STYLE; "" when it says
# nothing. Rigger's side wins over the rig's root, as for `requires`. Sets
# variables rather than printing: scan must not fork for a rig without one.
#
# One line is a path (~/ works), an optional other is `style <word>`. The file
# comes from a rig: nothing in it is expanded, and a value with a control
# character in it is dropped.
rigart_palette() {
    local name="$1" root="$2" file line path="" left=100
    RIGART_PALETTE=""; RIGART_STYLE=""
    file="$RIGGER_CONFIG/rigs/$name/palette"
    [[ -e "$file" ]] || file="$root/palette"
    [[ -f "$file" && -r "$file" ]] || return 0
    # Bounded, and without NULs, which `read` skips uncounted: it is a rig's file.
    while (( left-- > 0 )) && { IFS= read -r -n 4096 line || [[ -n "$line" ]]; }; do
        line="${line#"${line%%[![:space:]]*}"}"; line="${line%"${line##*[![:space:]]}"}"
        case "$line" in
            ""|\#*) ;;
            "style "*)
                line="${line#style }"; line="${line#"${line%%[![:space:]]*}"}"
                case "$line" in grid|serpentine|drift) RIGART_STYLE="$line" ;; esac ;;
            *) [[ -n "$path" ]] || path="$line" ;;
        esac
    done < <(head -c 8192 -- "$file" 2>/dev/null | tr -d '\0')
    [[ "$path" != "~/"* ]] || path="$HOME/${path#"~/"}"
    [[ "$path" == /* && "$path" != *[[:cntrl:]]* && -f "$path" && -r "$path" ]] || return 0
    RIGART_PALETTE="$path"
}

# Choose (or with "-" forget) a rig's logo or wallpaper on rigger's side.
rigart_set() {
    local name="$1" kind="$2" file="$3" exts ext dest
    rigs_path "$name" >/dev/null 2>&1 || { echo "rigger: no rig called \"$name\"" >&2; return 1; }
    case "$kind" in
        logo)      exts="svg png" ;;
        wallpaper) exts="$RIGART_IMAGES" ;;
        *) echo "rigger: $kind is neither logo nor wallpaper" >&2; return 1 ;;
    esac
    # The name is a directory under rigs/: one that walks out of it is refused,
    # even when it was written into rigs.conf by hand.
    case "$name" in
        .|..|*/*) echo "rigger: \"$name\" can't be a rig's folder name" >&2; return 1 ;;
    esac
    dest="$RIGGER_CONFIG/rigs/$name"

    if [[ "$file" != "-" ]]; then
        [[ -f "$file" ]] || { echo "rigger: no such file: $file" >&2; return 1; }
        ext="${file##*.}"; ext="${ext,,}"
        [[ " $exts " == *" $ext "* ]] \
            || { echo "rigger: a $kind has to be one of: $exts" >&2; return 1; }
    fi

    # Whatever was chosen before goes, in any format, so the lookup can't find
    # an older choice in a format it prefers.
    for e in $exts; do rm -f "$dest/$kind.$e"; done
    [[ "$file" == "-" ]] && return 0

    mkdir -p "$dest"
    cp -- "$file" "$dest/$kind.$ext"
}
