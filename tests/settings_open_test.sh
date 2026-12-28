#!/usr/bin/env bash
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" TMP
unset XDG_CONFIG_HOME XDG_STATE_HOME PYTHONPATH
mkdir -p "$HOME" "$TMP/bin"

failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

cat > "$TMP/bin/python3" <<'SH'
#!/bin/sh
echo "$*" >> "$TMP/python.log"
case "$*" in
    "-m rigger_settings") exit "$WINDOW" ;;
    *Adw*) exit "$ADW" ;;
esac
SH
printf '#!/bin/sh\n[ -e "$TMP/open" ]\n' > "$TMP/bin/pgrep"
printf '#!/bin/sh\necho "$*" > "$TMP/killed"\n' > "$TMP/bin/pkill"
printf '#!/bin/sh\necho "$*" > "$TMP/note"\n' > "$TMP/bin/notify-send"
chmod +x "$TMP/bin/"*
export PATH="$TMP/bin:$PATH"

run() {
    export WINDOW="$1" ADW="$2"
    rm -f "$TMP/python.log" "$TMP/note" "$TMP/killed"
    ERR="$("$REPO/bin/rigger" settings 2>&1 >/dev/null)"; RC=$?
}

run 0 0
[[ $RC == 0 && "$(cat "$TMP/python.log")" == "-m rigger_settings" ]] \
    && ok "the window is started at once, with nothing checked before it" || bad "rc $RC, ran: $(cat "$TMP/python.log")"

run 1 1
[[ $RC == 1 && "$ERR" == *"needs libadwaita"* && "$(cat "$TMP/note")" == *"needs libadwaita"* ]] \
    && ok "it didn't start: what is missing is named" || bad "rc $RC: $ERR"

run 1 0
[[ $RC == 1 && ! -e "$TMP/note" ]] && ok "it failed with nothing missing: no word about packages" || bad "rc $RC: $ERR"

run 143 1
[[ $RC == 143 && ! -e "$TMP/note" ]] && ok "closed by a signal: nothing is checked" || bad "rc $RC: $ERR"

: > "$TMP/open"; run 0 0
[[ $RC == 0 && -e "$TMP/killed" && ! -e "$TMP/python.log" ]] && ok "open already: it is closed" || bad "rc $RC, killed: $(cat "$TMP/killed" 2>&1)"

exit $failed
