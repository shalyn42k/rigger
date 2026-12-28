
health__timeout() { echo "${RIGGER_CHECK_TIMEOUT:-5}"; }

health__emit() {
    local f=() v
    for v in "$@"; do
        v="${v//$'\t'/ }"; v="${v//$'\n'/ }"; v="${v//$'\r'/ }"
        f+=("$v")
    done
    local IFS=$'\t'
    printf '%s\n' "${f[*]}"
}

health__trim() {
    local s="$1"
    s="${s#"${s%%[![:space:]]*}"}"
    s="${s%"${s##*[![:space:]]}"}"
    printf -v "$2" '%s' "$s"
}

health__split() {
    local parts=() p
    IFS='|' read -r -a parts <<< "$1"
    (( ${#parts[@]} <= 3 )) || return 1
    health__trim "${parts[0]:-}" H_VALUE
    health__trim "${parts[1]:-}" H_HOW
    health__trim "${parts[2]:-}" H_EFFECT
    [[ -n "$H_VALUE" ]]
}

health__path() {
    local p="$1"
    [[ "$p" == "~/"* ]] && p="$HOME/${p#"~/"}"
    printf '%s' "$p"
}

health__have_font() {
    command -v fc-list >/dev/null 2>&1 || return 1
    fc-list : family 2>/dev/null | tr ',' '\n' \
        | sed 's/^[[:space:]]*//; s/[[:space:]]*$//' | grep -Fxi -e "$1" >/dev/null
}

health__missing_libs() {
    local dir="$1" f out lib
    while IFS= read -r -d '' f; do
        out="$(ldd "$f" 2>&1 || true)"
        while IFS= read -r lib; do
            [[ "$lib" == *"not found"* ]] || continue
            health__trim "${lib%%=>*}" lib
            printf '%s needs %s\n' "${f##*/}" "$lib"
        done <<< "$out"
    done < <(find -L "$dir" -maxdepth 3 -name '*.so' -print0 2>/dev/null | sort -z)
}

health__test_one() {
    local lineno="$1" fatal="$2" kind="$3" v="$H_VALUE" detail p
    case "$kind" in
        bin)
            if [[ "$v" == */* || "$v" == *[[:space:]]* ]]; then
                health__emit 0 requires "requires:$lineno" "" "" \
                    "requires:$lineno: bin \"$v\" must be a plain command name (no / or spaces)"
            elif ! type -P -- "$v" >/dev/null 2>&1; then
                health__emit "$fatal" bin "$v" "$H_HOW" "$H_EFFECT" "command \"$v\" is not on PATH"
            fi ;;
        font)
            health__have_font "$v" \
                || health__emit "$fatal" font "$v" "$H_HOW" "$H_EFFECT" "font \"$v\" is not installed" ;;
        file|libs)
            p="$(health__path "$v")"
            if [[ "$p" != /* ]]; then
                health__emit 0 requires "requires:$lineno" "" "" \
                    "requires:$lineno: $kind \"$v\" must start with / or ~/"
            elif [[ "$kind" == file ]]; then
                [[ -e "$p" ]] \
                    || health__emit "$fatal" file "$v" "$H_HOW" "$H_EFFECT" "file $v does not exist"
            elif [[ ! -d "$p" ]]; then
                health__emit "$fatal" libs "$v" "$H_HOW" "$H_EFFECT" "folder $v does not exist"
            else
                detail="$(health__missing_libs "$p" | paste -sd ';' - | sed 's/;/; /g')"
                [[ -z "$detail" ]] || health__emit "$fatal" libs "$v" "$H_HOW" "$H_EFFECT" "$detail"
            fi ;;
    esac
}

health__read_requires() {
    local file="$1" line lineno=0 fatal kind rest
    while IFS= read -r line || [[ -n "$line" ]]; do
        lineno=$((lineno + 1))
        line="${line%$'\r'}"
        health__trim "$line" line
        [[ -z "$line" || "$line" == "#"* ]] && continue
        fatal=0
        if [[ "$line" == "!"* ]]; then fatal=1; line="${line#!}"; fi
        kind="${line%%[[:space:]]*}"
        health__trim "${line#"$kind"}" rest
        case "$kind" in
            bin|font|file|libs) ;;
            *) health__emit 0 requires "requires:$lineno" "" "" \
                   "requires:$lineno: unknown kind \"$kind\""
               continue ;;
        esac
        if ! health__split "$rest"; then
            health__emit 0 requires "requires:$lineno" "" "" \
                "requires:$lineno: expected \"$kind <value> [| how] [| effect]\""
            continue
        fi
        health__test_one "$lineno" "$fatal" "$kind"
    done < "$file"
}

health__run_check() {
    local name="$1" script path out rc=0 line fatal text found=0 secs
    script="$(rig_file "$name" check)" || return 0
    if [[ ! -x "$script" || -d "$script" ]]; then
        health__emit 0 check check "" "" "check is not executable"
        return 0
    fi
    path="$(rigs_path "$name")" || return 0
    secs="$(health__timeout)"
    out="$(mktemp)"
    timeout -k 1 "$secs" "$script" "$path" < /dev/null > "$out" 2>/dev/null || rc=$?
    if (( rc == 124 || rc == 137 )); then
        health__emit 0 check check "" "" "check did not finish in $secs s"
        rm -f "$out"
        return 0
    fi
    while IFS= read -r line || [[ -n "$line" ]]; do
        fatal=0
        if [[ "$line" == "!need "* ]]; then fatal=1; text="${line#'!need '}"
        elif [[ "$line" == "need "* ]]; then text="${line#'need '}"
        else continue
        fi
        health__split "$text" || continue
        found=1
        health__emit "$fatal" check "$H_VALUE" "$H_HOW" "$H_EFFECT" "$H_VALUE"
    done < "$out"
    rm -f "$out"
    if (( rc != 0 && ! found )); then
        health__emit 0 check check "" "" "check failed (exit $rc)"
    fi
    return 0
}

health__autostart() {
    local limit="${RIGGER_STARTS_TIMEOUT:-10}"
    [[ "$limit" =~ ^[1-9][0-9]*$ ]] || limit=10
    ( ulimit -v 2097152 2>/dev/null || true
      RIGGER_ROOT="$RIGGER" RIGGER_RIG="$1" exec timeout -k 1 "$limit" lua -e '
        package.path = os.getenv("RIGGER_ROOT") .. "/lib/?.lua;" .. package.path
        local _, _, _, _, _, starts = require("rigload").load(os.getenv("RIGGER_RIG"), nil, true)
        io.write("\0")
        for _, cmd in ipairs(starts) do io.write((cmd:gsub("%z", "")), "\0") end
    ' < /dev/null > "$2" 2>/dev/null )
}

health__program() {
    local -a w=()
    local i=0
    H_PROGRAM=""
    read -r -d '' -a w <<< "$1" || true
    while true; do
        case "${w[i]:-}" in
            [A-Za-z_]*=*)
                [[ "${w[i]%%=*}" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || break
                case "${w[i]}" in *[\'\"\`]*|*'$('*) return 0 ;; esac
                i=$((i + 1)) ;;
            env|exec) i=$((i + 1)) ;;
            sleep) [[ "${w[i+2]:-}" == "&&" ]] || break; i=$((i + 3)) ;;
            uwsm)  [[ "${w[i+1]:-}" == app && "${w[i+2]:-}" == -- ]] || break; i=$((i + 3)) ;;
            *) break ;;
        esac
    done
    local word="${w[i]:-}"
    word="${word%%[;&|<>]*}"
    case "$word" in
        ""|-*|*[\'\"\`\$\(\)\\]*|*[*?]*|*[[:cntrl:]]*) return 0 ;;
    esac
    case "$(type -t -- "$word" || true)" in builtin|keyword) return 0 ;; esac
    H_PROGRAM="$word"
}

health_absent() {
    local name="$1" hypr root cmd path rest list out=""
    local -A seen=()
    hypr="$(rigs_hypr "$name")" || return 0
    root="$(rigs_root "$name")" || root=""
    list="$(mktemp)"
    if ! health__autostart "$name" "$list" || ! IFS= read -r -d '' _ < "$list"; then
        rm -f "$list"
        printf 'what it starts could not be read'
        return 0
    fi
    while IFS= read -r -d '' cmd; do
        health__program "$cmd"
        [[ -n "$H_PROGRAM" && -z "${seen[$H_PROGRAM]:-}" ]] || continue
        seen[$H_PROGRAM]=1
        case "$H_PROGRAM" in
            "~/.config/hypr/"*) path="$hypr/${H_PROGRAM#"~/.config/hypr/"}" ;;
            "~/.config/"*)
                rest="${H_PROGRAM#"~/.config/"}"
                if [[ -n "$root" && -e "$root/${rest%%/*}" ]]; then path="$root/$rest"
                else path="${XDG_CONFIG_HOME:-$HOME/.config}/$rest"; fi ;;
            "~/"*)              path="$(health__path "$H_PROGRAM")" ;;
            *)                  path="" ;;
        esac
        if [[ -n "$path" ]]; then
            [[ -e "$path" ]] && continue
        else
            type -P -- "$H_PROGRAM" >/dev/null 2>&1 && continue
        fi
        out+="${out:+, }$H_PROGRAM"
    done < <({ IFS= read -r -d '' _ || true; cat; } < "$list")
    rm -f "$list"
    [[ -z "$out" ]] || printf 'starts, but not installed: %s' "$out"
}

health_scan() {
    local name="$1" file
    if file="$(rig_file "$name" requires)" && [[ -f "$file" ]]; then
        health__read_requires "$file"
    fi
    health__run_check "$name"
    return 0
}

health_declares() {
    rig_file "$1" requires >/dev/null 2>&1 || rig_file "$1" check >/dev/null 2>&1
}

health_headline() {
    if [[ "$1" == libs ]]; then
        printf 'libs %s: %s' "$2" "$3"
    else
        printf '%s' "$3"
    fi
}

health_unpack() {
    local rest="$1" f
    for f in N_FATAL N_KIND N_VALUE N_HOW N_EFFECT; do
        printf -v "$f" '%s' "${rest%%$'\t'*}"
        rest="${rest#*$'\t'}"
    done
    N_DETAIL="$rest"
}

health_text() {
    local t
    t="$(health_headline "$1" "$2" "$5")"
    [[ -z "$4" ]] || t+=" — $4"
    [[ -z "$3" ]] || t+=" (fix: $3)"
    printf '%s' "$t"
}
