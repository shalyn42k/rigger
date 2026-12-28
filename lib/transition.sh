
transition_names() {
    local f n
    for f in "$RIGGER"/src/switch/transitions/*.qml; do
        [[ -f "$f" ]] || continue
        n="$(basename "$f" .qml)"
        [[ "$n" =~ ^[a-z0-9-]+$ ]] && echo "$n"
    done
    return 0
}

transition_read() {
    local file="$1" line
    [[ -r "$file" && -f "$file" ]] || return 1
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line%$'\r'}"
        line="${line#"${line%%[![:space:]]*}"}"
        line="${line%"${line##*[![:space:]]}"}"
        [[ -z "$line" || "$line" == \#* ]] && continue
        printf '%s\n' "$line"
        return 0
    done < "$file"
    return 0
}

transition_show() {
    local v
    v="$(printf '%s' "$1" | LC_ALL=C tr -cd '[:print:]')"
    printf '%s' "${v:0:40}"
}

transition_expected_ms() {
    local rig="$1" dir f
    dir="$(rigger_state_dir)"
    local files=("$dir/last-switch")
    local i
    for i in 1 2 3 4 5 6 7 8 9; do files+=("$dir/last-switch.$i"); done
    local vals=()
    local v
    for f in "${files[@]}"; do
        [[ -f "$f" ]] || continue
        v="$(awk -v rig="$rig" '
            NR == 1 { ok = ($1 == "switch" && $3 == "->" && $4 == rig && $2 != rig); if (!ok) exit; next }
            $1 == "overlay" && $2 == "wallpaper" && $4 ~ /^[0-9]+$/ { wall = $4 }
            $1 == "active" && $2 == rig && $3 ~ /^[0-9]+$/ { act = $3 }
            END { if (ok) { if (wall != "") print wall; else if (act != "") print act } }
        ' "$f" 2>/dev/null)" || continue
        [[ "$v" =~ ^[0-9]+$ ]] && vals+=("$v")
    done
    local n=${#vals[@]}
    if (( n == 0 )); then
        echo 0
        return 0
    fi
    local sorted
    sorted="$(printf '%s\n' "${vals[@]}" | sort -n)"
    mapfile -t vals <<< "$sorted"
    if (( n % 2 )); then
        echo $(( 10#${vals[n / 2]} ))
    else
        echo $(( (10#${vals[n / 2 - 1]} + 10#${vals[n / 2]}) / 2 ))
    fi
}

transition_set() {
    local rig="$1" value="$2" dest dir tmp
    if [[ -n "$rig" ]]; then
        rigs_path "$rig" >/dev/null 2>&1 || { echo "rigger: no rig called \"$rig\"" >&2; return 1; }
        case "$rig" in
            .|..|*/*) echo "rigger: \"$rig\" can't be a rig's folder name" >&2; return 1 ;;
        esac
        dir="$RIGGER_CONFIG/rigs/$rig"
    else
        dir="$RIGGER_CONFIG"
    fi
    dest="$dir/transition"

    if [[ "$value" == "-" ]]; then
        rm -f -- "$dest"
        return 0
    fi
    local known
    known="$(transition_names)"
    grep -qxF -- "$value" <<< "$known" || {
        echo "rigger: \"$(transition_show "$value")\" is not a transition (one of: $(tr '\n' ' ' <<< "$known" | sed 's/ $//'))" >&2
        return 1
    }

    mkdir -p -- "$dir"
    tmp="$(mktemp "$dir/.transition.XXXXXX")" || return 1
    printf '%s\n' "$value" > "$tmp" \
        && [[ "$(transition_read "$tmp")" == "$value" ]] \
        && chmod 644 -- "$tmp" \
        && mv -f -- "$tmp" "$dest" || {
        rm -f -- "$tmp"
        echo "rigger: couldn't write $dest" >&2
        return 1
    }
}
