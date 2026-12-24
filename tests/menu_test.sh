#!/usr/bin/env bash
# `rigger menu [<rig>]`: with a rig name the switcher starts pointed at that rig
# (RIGGER_SWITCH_TO reaches qs); without one it is unchanged; with a name and a
# switcher already open it leaves the switcher alone instead of closing it.
#
# /usr/bin/qs is a fixed path on purpose (a fake on PATH must not satisfy it), so
# the test runs a copy of bin/rigger in a throwaway repo with that one path
# pointed at a stand-in. pgrep and pkill are stand-ins on PATH.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
while [ "$REPO" != / ] && [ ! -f "$REPO/rigs.conf.example" ]; do REPO="$(dirname "$REPO")"; done
[ -f "$REPO/rigs.conf.example" ] || { echo "FAIL: repo root not found"; exit 1; }

failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/repo/bin" "$TMP/fakebin" "$TMP/run"
touch "$TMP/repo/rigs.conf.example"; cp -r "$REPO/lib" "$TMP/repo/lib"
sed "s|/usr/bin/qs|$TMP/qs|g" "$REPO/bin/rigger" > "$TMP/repo/bin/rigger"
chmod +x "$TMP/repo/bin/rigger"

cat > "$TMP/qs" <<'EOF_QS'
#!/bin/sh
d="$(dirname "$0")"
echo "started" >> "$d/qs.log"
if [ "${RIGGER_SWITCH_TO+set}" = set ]; then echo "to=$RIGGER_SWITCH_TO" > "$d/qs.env"; else echo "unset" > "$d/qs.env"; fi
EOF_QS
cat > "$TMP/fakebin/pgrep" <<'EOF_PG'
#!/bin/sh
[ -e "$(dirname "$0")/../open" ]
EOF_PG
cat > "$TMP/fakebin/pkill" <<'EOF_PK'
#!/bin/sh
echo killed >> "$(dirname "$0")/../pkill.log"
EOF_PK
chmod +x "$TMP/qs" "$TMP/fakebin/pgrep" "$TMP/fakebin/pkill"

unset RIGGER_SWITCH_TO
run() { env PATH="$TMP/fakebin:$PATH" XDG_RUNTIME_DIR="$TMP/run" "$TMP/repo/bin/rigger" menu "$@"; }
reset() { rm -f "$TMP/qs.log" "$TMP/qs.env" "$TMP/pkill.log" "$TMP/open"; }

reset; run alpha
[ "$(cat "$TMP/qs.env" 2>/dev/null)" = "to=alpha" ] && ok "menu <rig>: RIGGER_SWITCH_TO=alpha reaches qs" || bad "menu <rig>: variable did not reach qs"

reset; run "Bob's rig"
[ "$(cat "$TMP/qs.env" 2>/dev/null)" = "to=Bob's rig" ] && ok "menu <rig>: name arrives byte for byte" || bad "menu <rig>: odd name changed"

reset; run
[ "$(cat "$TMP/qs.env" 2>/dev/null)" = "unset" ] && ok "menu: no name, variable absent" || bad "menu: variable present without a name"

reset; RIGGER_SWITCH_TO=stale run
[ "$(cat "$TMP/qs.env" 2>/dev/null)" = "unset" ] && ok "menu: a stale RIGGER_SWITCH_TO is not passed on" || bad "menu: stale variable leaked"

reset; touch "$TMP/open"
run alpha; rc=$?
if [ "$rc" -eq 0 ] && [ ! -e "$TMP/pkill.log" ] && [ ! -e "$TMP/qs.log" ]; then
    ok "menu <rig> with a switcher open: left open, exit 0"
else
    bad "menu <rig> with a switcher open: rc=$rc killed=$([ -e "$TMP/pkill.log" ] && echo yes || echo no) started=$([ -e "$TMP/qs.log" ] && echo yes || echo no)"
fi

reset; touch "$TMP/open"
run; rc=$?
if [ "$rc" -eq 0 ] && [ -e "$TMP/pkill.log" ] && [ ! -e "$TMP/qs.log" ]; then
    ok "menu with a switcher open: toggled off as before"
else
    bad "menu with a switcher open: toggle changed (rc=$rc)"
fi

[ "$failed" -eq 0 ] && echo "menu: all ok" || echo "menu: FAILED"
exit "$failed"
