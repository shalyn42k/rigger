#!/usr/bin/env bash
# Switch to a shell that misbehaves, in a Hyprland of its own, and see what
# rigger and its switcher do about it.
#
#   tests/nested.sh [--monitors 1|2] [--out <folder>] [scenario ...]
#
# Without --monitors every scenario runs with 1 and with 2. Screenshots and logs
# go to <folder>/<scenario>-<monitors>/ (default: a new temporary folder).
#
# Every run is a bwrap of its own: its own HOME, XDG_RUNTIME_DIR, processes and
# no network, with stand-ins for systemd, notifications and gsettings. Nothing
# of the session you run it from is visible inside.
#
# Exit 1 if something that must hold did not: the switch ends, `active` is
# right, rigger's keys are there, the overlay goes by its limit, the way back
# works. The `pointer` scenario holds something else: Enter in a picker opened
# under a resting pointer takes the marked rig, a moved pointer chooses, a click
# works without a move. `locked` locks the session with a real lock client that
# belongs to the rig on screen: the switch is refused, the lock lives and opens,
# and the switch goes through afterwards. `colours` opens the picker over rigs
# with a wallpaper and looks at every frame: it must never change its colours
# while it is open. `early` is only measured: how long before the last part of the new
# shell was on screen the overlay had gone (negative: it went after).
#
# Not named *_test.sh: CI has no compositor to run it in.
set -uo pipefail

SCENARIOS=(plain slow-wall low-wall widgets bare slow-bar slow-content no-bar no-wall dies broken-lua kept-dead slow-all pointer locked colours)
# The switcher gives a new wallpaper 8 s after `active:`; fading takes 0.3 s.
CEILING_MS=8000

# ── inside the sandbox ──────────────────────────────────────────────────────

now_ms() { local t="${EPOCHREALTIME//[.,]/}"; echo $(( 10#$t / 1000 )); }

# Wait up to <seconds> for a command to succeed.
wait_for() {
    local end=$(( $(now_ms) + $1 * 1000 )); shift
    until "$@"; do
        (( $(now_ms) < end )) || return 1
        sleep 0.03
    done
}

# The stand-ins. systemd's keep one pid per unit; stop waits until the program
# is gone, as the real one does.
make_fakes() {
    mkdir -p /tmp/fake /tmp/units /tmp/described /tmp/cgroups
    cat > /tmp/fake/systemctl <<'FAKE'
#!/usr/bin/env bash
live() { [[ -f /tmp/units/$1 ]] && kill -0 "$(< /tmp/units/$1)" 2>/dev/null; }
case "$*" in
    *list-units*)
        for f in /tmp/units/*; do
            n="${f##*/}"
            live "$n" && echo "$n.scope loaded active running x"
        done ;;
    *" stop "*|*" kill "*)
        names=()
        for a in "$@"; do
            n="${a%.scope}"
            [[ "$n" != "$a" ]] && live "$n" && { names+=("$n"); kill "$(< /tmp/units/$n)"; }
        done
        [[ "$*" == *" stop "* ]] || exit 0
        for (( i = 0; i < 80; i++ )); do
            left=0
            for n in "${names[@]}"; do live "$n" && left=1; done
            (( left )) || break
            sleep 0.05
        done
        for n in "${names[@]}"; do live "$n" && kill -9 "$(< /tmp/units/$n)"; done ;;
    *" show "*)
        n="${*: -1}"; n="${n%.scope}"
        live "$n" || { echo ActiveState=inactive; exit 0; }
        # What a cgroup would hold: the program and all it has started.
        mkdir -p "$RIGGER_CGROUPS/$n"
        pids="$(< /tmp/units/$n)" all=""
        while [[ -n "$pids" ]]; do all+="$pids"$'\n'; pids="$(pgrep -P "${pids//$'\n'/,}")"; done
        printf '%s' "$all" > "$RIGGER_CGROUPS/$n/cgroup.procs"
        printf '%s\n' ActiveState=active "ControlGroup=/$n" "Description=$(< "/tmp/described/$n")" \
            "ActiveEnterTimestamp=$(date -r "/tmp/units/$n" "+%a %F %T %Z")" ;;
esac
exit 0
FAKE
    # A session bus with no tray and nobody else on it.
    cat > /tmp/fake/busctl <<'FAKE'
#!/bin/sh
case "$*" in *NameHasOwner*) echo "b false" ;; *) exit 1 ;; esac
FAKE
    cat > /tmp/fake/systemd-run <<'FAKE'
#!/usr/bin/env bash
unit= described=
while (( $# )); do
    case "$1" in
        --unit=*) unit="${1#--unit=}" ;;
        --description=*) described="${1#--description=}" ;;
        --) shift; break ;;
    esac
    shift
done
printf '%s\n' "$described" > "/tmp/described/${unit%.scope}"
echo $$ > "/tmp/units/${unit%.scope}"
exec "$@"
FAKE
    local name
    for name in notify-send gsettings dbus-update-activation-environment; do
        printf '#!/bin/sh\necho "%s $*" >> /out/calls\n' "$name" > "/tmp/fake/$name"
    done
    chmod +x /tmp/fake/*
}

# A copy of the test rig in ~/rigs/<name>, with its own shell, colour, keys, log
# and the knobs given as NAME=value.
make_rig() {
    local name="$1" color="$2" key1="$3" key2="$4" dir="$HOME/rigs/$1" knob lines
    shift 4
    mkdir -p "$dir"
    cp -R /src/tests/shell/.config "$dir/.config"
    chmod -R u+w "$dir"
    mv "$dir/.config/quickshell/testshell" "$dir/.config/quickshell/$name"
    # Every knob is written, the ones that are off too: the compositor keeps a
    # variable it was once given, and the other copy must not inherit it.
    local -A set=([T_WALL_MS]=0 [T_BAR_MS]=0 [T_CONTENT_MS]=0 [T_DIE_MS]=0 [T_NO_WALL]=0 [T_NO_BAR]=0 [T_LOW_WALL]=0 [T_WIDGETS]=0
                  [T_COLOR]="$color" [T_NS]="$name" [T_LOG]="/tmp/shown-$name")
    for knob in "$@"; do set["${knob%%=*}"]="${knob#*=}"; done
    lines=""
    for knob in "${!set[@]}"; do lines+="hl.env(\"$knob\", \"${set[$knob]}\")"$'\n'; done
    local lua="$dir/.config/hypr/hyprland.lua" text
    text="$(< "$lua")"
    text="${text/'-- KNOBS'$'\n''hl.env("T_COLOR", "#35507a")'/"${lines%$'\n'}"}"
    text="${text/'qs -c testshell'/"qs -c $name"}"
    text="${text/'SUPER + F9"'/"SUPER + $key1\""}"
    text="${text/'SUPER + F10"'/"SUPER + $key2\""}"
    printf '%s\n' "$text" > "$lua"
}

# Layer openings and closings, with the time each was heard.
watch_layers() {
    python3 -I -c '
import os, socket, sys, time
s = socket.socket(socket.AF_UNIX)
s.connect(sys.argv[1])
with open(sys.argv[2], "a", buffering=1) as out:
    for line in s.makefile(errors="replace"):
        event, _, data = line.rstrip("\n").partition(">>")
        if event in ("openlayer", "closelayer"):
            out.write("%d %s %s\n" % (time.time() * 1000, event, data))
' "$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/.socket2.sock" /tmp/layers
}

# How many of the switcher's windows are up, and when the last one closed.
overlay_up() { awk '$3 == "rigswitch" { n += $2 == "openlayer" ? 1 : -1 } END { print n + 0 }' /tmp/layers; }
overlay_gone_at() { awk '$3 == "rigswitch" && $2 == "closelayer" { t = $1 } END { print t }' /tmp/layers; }
overlay_went() { grep -q 'openlayer rigswitch' /tmp/layers && [[ "$(overlay_up)" == 0 ]]; }

# `<modmask> <key>` of every bind.
binds() { hyprctl binds | awk '/modmask:/ { m = $2 } /^[ \t]*key:/ { print m, $2 }'; }
# How many of these keys are bound with this modmask.
bound() {
    local mod="$1" key n=0 all; shift
    all="$(binds)"
    for key in "$@"; do grep -qxF "$mod $key" <<< "$all" && n=$((n + 1)); done
    echo "$n"
}

# Has <rig> said every <kind> on every monitor?
all_shown() {
    local rig="$1" kind m; shift
    for kind in "$@"; do
        for m in "${MONITORS[@]}"; do
            grep -q " $kind $m\$" "/tmp/shown-$rig" 2>/dev/null || return 1
        done
    done
}

# The log is not there yet when the menu starts: the name is matched each time.
problem_said() { grep -qs '^problem: ' "$XDG_RUNTIME_DIR"/rigswitch-"$1"-*.log; }

# `rigger menu <rig>`, followed to the end of the overlay. Sets T0 (the switch's
# start, by the switcher's own clock: it is in the name of its log), GONE (ms
# after T0, empty if the overlay never went), FADE, REASON and ACTIVE_AT, and
# leaves a screenshot of the moment in /out/<prefix>-over.png.
run_switch() {
    local rig="$1" prefix="$2" menu log
    : > /tmp/layers
    rm -f "$XDG_RUNTIME_DIR"/rigswitch-*.log
    timeout 45 "$HOME/.config/hypr-shared/bin/rigger" menu "$rig" > "/out/$prefix-menu.log" 2>&1 &
    menu=$!
    T0=""; GONE=""; FADE=""; REASON=""; ACTIVE_AT=""
    # The words about an error are only up while the overlay holds.
    (( ${broken:-0} )) && [[ "$rig" == b ]] \
        && ( wait_for 25 problem_said "$rig" && sleep 2.5 && grim "/out/$prefix-problem.png" ) &
    if wait_for 30 overlay_went; then
        grim "/out/$prefix-over.png"
        GONE="$(overlay_gone_at)"
    fi
    for log in "$XDG_RUNTIME_DIR"/rigswitch-"$rig"-*.log; do
        [[ -f "$log" ]] || continue
        cp "$log" "/out/$prefix-switch.log"
        T0="${log##*/rigswitch-"$rig"-}"; T0="${T0%%-*}"
    done
    wait "$menu" 2>/dev/null
    local last="$HOME/.local/state/rigger/last-switch"
    cp "$last" "/out/$prefix-last-switch" 2>/dev/null
    read -r FADE REASON < <(awk '$1 == "overlay" && $2 == "fade" { print $3, $4 }' "$last" 2>/dev/null)
    ACTIVE_AT="$(awk '$1 == "overlay" && $2 == "active" { print $3 }' "$last" 2>/dev/null)"
    [[ -n "$T0" && -n "$GONE" ]] && GONE=$(( GONE - T0 )) || GONE=""
}

# What must hold after a switch to <rig>, its keys or not.
FAILS=()
must_after() {
    local rig="$1" what="$2"
    [[ "$(head -1 "$HOME/.local/state/rigger/active")" == "$rig" ]] || FAILS+=("$what: active is not $rig")
    grep -q "^active $rig " "/out/$what-last-switch" 2>/dev/null \
        && [[ "$(tail -n 1 "/out/$what-switch.log" 2>/dev/null)" == "active: $rig" ]] \
        || FAILS+=("$what: the switch did not end")
    [[ "$(bound 65 D B)" == 2 ]] || FAILS+=("$what: rigger's keys are missing")
    if [[ -z "$GONE" ]]; then
        FAILS+=("$what: the overlay did not go")
    elif [[ -z "$ACTIVE_AT" ]] || (( GONE > ACTIVE_AT + CEILING_MS + 1500 )); then
        FAILS+=("$what: the overlay outstayed its limit ($GONE ms)")
    fi
}

# ── the pointer ──
# The sandbox has no mouse, so the seat has no pointer until one is made: a
# virtual pointer (zwlr_virtual_pointer_v1), kept for as long as the fifo is
# open. It takes lines: `move <x> <y>` in layout coordinates, and `click`. The
# compositor's own cursor.move tells a surface already under the pointer
# nothing, so the moves go through here, like a mouse's.
virtual_pointer() {
    mkfifo /tmp/pointer
    python3 -I -c '
import os, socket, struct, sys, time
s = socket.socket(socket.AF_UNIX)
s.connect(os.path.join(os.environ["XDG_RUNTIME_DIR"], os.environ["WAYLAND_DISPLAY"]))
def send(obj, op, body=b""):
    s.sendall(struct.pack("<II", obj, (8 + len(body)) << 16 | op) + body)
def string(t):
    b = t.encode() + b"\0"
    return struct.pack("<I", len(b)) + b + b"\0" * (-len(b) % 4)
send(1, 1, struct.pack("<I", 2))        # get_registry
send(1, 0, struct.pack("<I", 3))        # sync
buf, found = b"", None
while True:
    buf += s.recv(65536)
    done = False
    while len(buf) >= 8 and len(buf) >= struct.unpack_from("<I", buf, 4)[0] >> 16:
        obj, word = struct.unpack_from("<II", buf)
        body, buf = buf[8:word >> 16], buf[word >> 16:]
        if obj == 2 and word & 0xffff == 0:
            name, size = struct.unpack_from("<II", body)
            if body[8:8 + size - 1] == b"zwlr_virtual_pointer_manager_v1":
                found = name
        done = done or obj == 3
    if done:
        break
send(2, 0, struct.pack("<I", found) + string("zwlr_virtual_pointer_manager_v1") + struct.pack("<II", 1, 4))
send(4, 0, struct.pack("<II", 0, 5))    # create_virtual_pointer
now = lambda: int(time.monotonic() * 1000) & 0xffffffff
width, height = int(sys.argv[2]), int(sys.argv[3])
for line in open(sys.argv[1]):
    what = line.split()
    if what[0] == "move":
        send(5, 1, struct.pack("<IIIII", now(), int(what[1]), int(what[2]), width, height))
        send(5, 4)                      # frame
        continue
    for state in (1, 0):
        send(5, 2, struct.pack("<III", now(), 0x110, state))
        send(5, 4)
        time.sleep(0.05)
' /tmp/pointer "$1" "$2" > /out/pointer.log 2>&1 &
    exec 7> /tmp/pointer
    sleep 0.5
}
# The compositor's own pointer and keyboard: what a hand would do.
point() { echo "move $1 $2" >&7; sleep 0.3; }
click() { echo click >&7; }
key() {
    local state
    for state in down up; do
        hyprctl dispatch "hl.dsp.send_key_state({ mods = '', key = '$1', state = '$state' })" >> /out/input.log 2>&1
    done
}
overlay_open() { [[ "$(overlay_up)" != 0 ]]; }

# Open the picker, do <action...>, and say in CHOSEN which rig was switched to.
CHOSEN=""
pick() {
    local prefix="$1" menu log; shift
    : > /tmp/layers
    rm -f "$XDG_RUNTIME_DIR"/rigswitch-*.log
    timeout 45 "$HOME/.config/hypr-shared/bin/rigger" menu > "/out/$prefix-menu.log" 2>&1 &
    menu=$!
    wait_for 15 overlay_open
    sleep 1.5      # the cards slide in
    "$@"
    sleep 0.3
    grim "/out/$prefix-picker.png"
    CHOSEN=""
    if [[ "$LAST" == click ]]; then click; else key Return; fi
    wait_for 30 overlay_went || FAILS+=("$prefix: the overlay did not go")
    for log in "$XDG_RUNTIME_DIR"/rigswitch-*.log; do
        [[ -f "$log" ]] || continue
        CHOSEN="${log##*/rigswitch-}"; CHOSEN="${CHOSEN%%-*}"
        wait_for 15 grep -q '^active: ' "$log" || FAILS+=("$prefix: the switch did not end")
    done
    wait "$menu" 2>/dev/null
}

# The picker opens under a pointer that rests on the other rig's card. The two
# cards are in the middle of the first screen, a above b.
pointer_scenario() {
    local monitors="$1" LAST=enter x y
    # The middle of the first screen, in the units the pointer moves in.
    read -r x y < <(hyprctl monitors | awk -v m="${MONITORS[0]}" '
        /^Monitor / { on = $2 == m; next }
        on && $2 == "at" { split($1, size, /[x@]/); split($3, at, "x") }
        on && $1 == "scale:" { printf "%d %d\n", at[1] + size[1] / $2 / 2, at[2] + size[2] / $2 / 2; exit }')
    local on_a=$(( y - 19 )) on_b=$(( y + 48 ))
    # shellcheck disable=SC2046  # two numbers: the size of all screens together
    virtual_pointer $(hyprctl monitors | awk '
        $2 == "at" { split($1, size, /[x@]/); split($3, at, "x"); w = size[1]; h = size[2]; ax = at[1]; ay = at[2] }
        $1 == "scale:" { if (ax + w / $2 > mw) mw = ax + w / $2; if (ay + h / $2 > mh) mh = ay + h / $2 }
        END { printf "%d %d", mw, mh }')
    point "$x" "$on_b"
    pick still true
    [[ "$CHOSEN" == a ]] || FAILS+=("a pointer at rest: Enter went to ${CHOSEN:-nothing}, not to the marked a")

    wait_for 10 all_shown a wall bar content
    pick moved point $(( x + 20 )) $(( on_b + 6 ))
    [[ "$CHOSEN" == b ]] || FAILS+=("a moved pointer: Enter went to ${CHOSEN:-nothing}, not to b")

    # Back on a, the pointer resting on the other card: a click needs no move.
    wait_for 10 all_shown b wall bar content
    point "$x" "$on_a"
    LAST=click
    pick click true
    [[ "$CHOSEN" == a ]] || FAILS+=("a click at rest went to ${CHOSEN:-nothing}, not to a")

    local must=ok IFS=';'
    (( ${#FAILS[@]} )) && must="FAIL ${FAILS[*]}"
    printf '%s\t' pointer "$monitors" "$(head -1 "$HOME/.local/state/rigger/active")" - - - - - - - - - > /out/row
    printf '%s\n' "$must" >> /out/row
}

# ── the lock ──
is_locked()   { hyprctl locked -j 2>/dev/null | grep -q '"locked": *true'; }
is_unlocked() { hyprctl locked -j 2>/dev/null | grep -q '"locked": *false'; }

# A lock screen as a program of the rig that is on: in one of rigger's units, so
# a switch would stop it. It opens when asked over quickshell's IPC.
locked_scenario() {
    local monitors="$1" rigger="$HOME/.config/hypr-shared/bin/rigger" rc=0
    mkdir -p /tmp/locker
    cat > /tmp/locker/shell.qml <<'QML'
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

ShellRoot {
    WlSessionLock {
        id: lock
        locked: true
        WlSessionLockSurface { color: "#101010" }
    }
    IpcHandler {
        target: "lock"
        function open(): void { lock.locked = false; }
    }
}
QML
    systemd-run --user --scope --unit=rigger-testlock -- qs -p /tmp/locker > /out/locker.log 2>&1 &
    wait_for 10 is_locked || FAILS+=("the session did not lock")
    hyprctl locked -j > /out/locked-answer 2>&1

    "$rigger" switch b --force > /out/refused.log 2>&1 || rc=$?
    [[ $rc == 1 ]] && grep -qx 'stage lock fail' /out/refused.log || FAILS+=("locked: not refused (exit $rc)")
    [[ "$(head -1 "$HOME/.local/state/rigger/active")" == a ]] || FAILS+=("locked: active moved")
    sleep 0.5
    kill -0 "$(< /tmp/units/rigger-testlock)" 2>/dev/null || FAILS+=("locked: the lock screen was stopped")
    is_locked || FAILS+=("locked: the session is no longer locked")

    qs ipc -p /tmp/locker call lock open >> /out/locker.log 2>&1
    wait_for 10 is_unlocked || FAILS+=("the lock did not open")
    rc=0
    "$rigger" switch b > /out/after.log 2>&1 || rc=$?
    [[ $rc == 0 && "$(tail -n 1 /out/after.log)" == "active: b" ]] || FAILS+=("unlocked: the switch failed (exit $rc)")
    wait_for 10 all_shown b wall bar content || FAILS+=("unlocked: the new shell did not come up")

    local must=ok IFS=';'
    (( ${#FAILS[@]} )) && must="FAIL ${FAILS[*]}"
    printf '%s\t' locked "$monitors" "$(head -1 "$HOME/.local/state/rigger/active")" - - - - - - - - - > /out/row
    printf '%s\n' "$must" >> /out/row
}

# ── the colours ──
# A wallpaper as big as a real one, so that reading its colours takes time.
big_png() {   # <file> <r> <g> <b>
    python3 -I -c '
import struct, sys, zlib
w, h = 4096, 2731
rgb = [int(c) for c in sys.argv[2:5]]
row = b"\0" + b"".join(bytes(min(255, c + (x * 7 + x // 9) % 40) for c in rgb) for x in range(w))
def chunk(kind, body):
    return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))
open(sys.argv[1], "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
    + chunk(b"IDAT", zlib.compress(row * h, 1)) + chunk(b"IEND", b""))
' "$@"
}

# Open the picker and close it again. Every frame of its panel goes to
# /tmp/frames-<name>/<ms since the key>.ppm; frames_said reads them.
open_picker() {   # <name>
    local name="$1" dir="/tmp/frames-$1" menu t0 x y
    read -r x y < <(hyprctl monitors | awk -v m="${MONITORS[0]}" '
        /^Monitor / { on = $2 == m; next }
        on && $2 == "at" { split($1, size, /[x@]/); split($3, at, "x") }
        on && $1 == "scale:" { printf "%d %d\n", at[1] + size[1] / $2 / 2, at[2] + size[2] / $2 / 2; exit }')
    mkdir -p "$dir"
    : > /tmp/layers
    t0="$(now_ms)"
    timeout 20 "$HOME/.config/hypr-shared/bin/rigger" menu > "/out/$name-menu.log" 2>&1 &
    menu=$!
    while (( $(now_ms) < t0 + 1800 )); do
        grim -g "$(( x - 170 )),$(( y - 100 )) 340x200" -t ppm "/tmp/frame.ppm" && mv /tmp/frame.ppm "$dir/$(printf %05d $(( $(now_ms) - t0 ))).ppm"
    done
    key Escape
    wait_for 10 overlay_went || FAILS+=("$name: the picker did not close")
    wait "$menu" 2>/dev/null
}

# `<name> <ms the panel was first seen at> <its colours in order>`: of the title
# (its letters: the mark before them has colours of its own),
# and of the marked card, the upper one, right of its name.
frames_said() {
    python3 -I -c '
import glob, os, sys
def hue(c):
    r, g, b = c
    return "red" if r > max(g, b) else "teal" if abs(g - b) < (g - r) / 2 else "green" if g > b else "blue"
said, first = [], None
for path in sorted(glob.glob("/tmp/frames-%s/*.ppm" % sys.argv[1])):
    head = open(path, "rb").read().split(b"\n", 3)
    w = int(head[1].split()[0])
    def at(x, y):
        i = (int(y * w / 340) * w + int(x * w / 340)) * 3
        return tuple(head[3][i:i + 3])
    title = max((at(x / 2, y) for x in range(308, 410) for y in range(26, 36)), key=sum)
    if max(title) < 110:
        continue
    if first is None:
        first = int(os.path.basename(path)[:-4])
    card = at(230, 81)
    names = ["grey" if max(title) - min(title) < 0.1 * max(title) else hue(title)]
    if max(card) - min(card) > 9:
        names.append(hue(card))
    for name in names:
        if not said or said[-1] != name:
            said.append(name)
print(sys.argv[1], first, *said)
' "$1" | tee -a /out/colours
}

colours_scenario() {
    local monitors="$1" art="$HOME/.config/rigger/rigs" name got
    mkdir -p "$art/a" "$art/b"
    big_png "$art/a/wallpaper.png" 170 60 40
    big_png "$art/b/wallpaper.png" 40 60 170
    # The first may open grey, when the colours take too long; none may change.
    for name in first second third; do open_picker "$name"; done
    big_png "$art/a/wallpaper.png" 40 150 60
    for name in changed after; do open_picker "$name"; done
    # A picture that can't be read: no colours will come, the panel opens grey.
    echo 'not a picture' > "$art/a/wallpaper.png"
    open_picker unreadable
    for name in first second third changed after unreadable; do
        got="$(frames_said "$name")"
        # One colour from the first frame to the last.
        [[ "$got" =~ ^"$name "[0-9]+\ [a-z]+$ ]] || { FAILS+=("$got"); continue; }
        case "$got" in
            *" red")   [[ "$name" == [fst]* ]] || FAILS+=("$got") ;;
            *" green") [[ "$name" == [ca]* ]] || FAILS+=("$got") ;;
            *" grey")  [[ "$name" == first || "$name" == changed || "$name" == unreadable ]] || FAILS+=("$got") ;;
            *) FAILS+=("$got") ;;
        esac
    done
    mkdir -p /out/frames && cp -R /tmp/frames-* /out/frames/

    local must=ok IFS=';'
    (( ${#FAILS[@]} )) && must="FAIL ${FAILS[*]}"
    printf '%s\t' colours "$monitors" "$(head -1 "$HOME/.local/state/rigger/active")" - - - - - - - - - > /out/row
    printf '%s\n' "$must" >> /out/row
}

inside() {
    local scenario="$1" monitors="$2"
    # First of all: nothing of the caller's session may have got in. This part
    # installs rigger into HOME, so it also refuses any HOME but the sandbox's.
    if [[ -n "${WAYLAND_DISPLAY:-}${HYPRLAND_INSTANCE_SIGNATURE:-}" \
          || "${HOME:-}" != /tmp/home || "${XDG_RUNTIME_DIR:-}" != /tmp/run \
          || ! -d /src/tests || ! -d /out || -n "$(ls -A /tmp/run 2>&1)" ]]; then
        echo "nested: the caller's session is reachable, stopping" >&2
        exit 2
    fi
    chmod 700 "$XDG_RUNTIME_DIR"

    local knobs=() kinds=(wall bar content) broken=0
    case "$scenario" in
        plain)        ;;
        slow-wall)    knobs=(T_WALL_MS=2500) ;;
        low-wall)     knobs=(T_LOW_WALL=1) ;;
        # The clear window must not pass for the wallpaper that follows it.
        widgets)      knobs=(T_WIDGETS=1 T_WALL_MS=2000) ;;
        slow-bar)     knobs=(T_BAR_MS=2500) ;;
        slow-content) knobs=(T_CONTENT_MS=2500) ;;
        no-bar)       knobs=(T_NO_BAR=1); kinds=(wall) ;;
        no-wall)      knobs=(T_NO_WALL=1); kinds=(bar content) ;;
        dies)         knobs=(T_DIE_MS=300) ;;
        broken-lua|kept-dead) broken=1; kinds=() ;;
        slow-all)     knobs=(T_WALL_MS=12000 T_BAR_MS=12000) ;;
        bare)         kinds=() ;;
        pointer|locked|colours) ;;
    esac

    make_fakes
    # A grey desktop, where the picker's own colours are what is seen.
    make_rig a "$([[ "$scenario" == colours ]] && echo '#404040' || echo '#35507a')" F5 F6
    make_rig b '#7a4a35' F9 F10 "${knobs[@]}"
    (( broken )) && echo 'this is not lua(' >> "$HOME/rigs/b/.config/hypr/hyprland.lua"
    [[ "$scenario" != bare ]] || sed -i '/qs -c b/d' "$HOME/rigs/b/.config/hypr/hyprland.lua"
    mkdir -p "$HOME/.config/rigger" "$HOME/.config/hypr-local"
    # Hyprland's own notices would sit on top of the screenshots. This is the
    # machine's config, so it holds for both rigs, a broken one included.
    cat > "$HOME/.config/hypr-local/hyprland.lua" <<'LUA'
hl.config({
    ecosystem = { no_update_news = true, no_donation_nag = true },
    misc = { disable_hyprland_logo = true, disable_splash_rendering = true,
             disable_watchdog_warning = true },
})
LUA
    printf 'a = ~/rigs/a\nb = ~/rigs/b\n' > "$HOME/.config/rigger/rigs.conf"
    /src/bin/rigger install > /out/install.log 2>&1 || { echo "install failed" >&2; exit 2; }

    kwin_wayland --virtual --width 1000 --height 700 --socket outer --no-lockscreen > /out/kwin.log 2>&1 &
    wait_for 15 test -S "$XDG_RUNTIME_DIR/outer" || { echo "kwin did not start" >&2; exit 2; }
    WAYLAND_DISPLAY=outer Hyprland > /out/hyprland.log 2>&1 &
    local sock=""
    hypr_up() { for sock in "$XDG_RUNTIME_DIR"/hypr/*/.socket2.sock; do [[ -S "$sock" ]] && return 0; done; return 1; }
    wait_for 20 hypr_up || { echo "Hyprland did not start" >&2; exit 2; }
    sock="${sock%/*}"
    export HYPRLAND_INSTANCE_SIGNATURE="${sock##*/}"
    # Its own display comes a moment after the control socket.
    display_up() { local d; for d in "$XDG_RUNTIME_DIR"/wayland-*; do [[ -S "$d" ]] && WAYLAND_DISPLAY="${d##*/}" && return 0; done; return 1; }
    wait_for 10 display_up || { echo "Hyprland opened no display" >&2; exit 2; }
    export WAYLAND_DISPLAY
    : > /tmp/layers
    watch_layers &

    if (( monitors == 2 )); then
        wait_for 10 hyprctl version > /dev/null 2>&1
        hyprctl output create headless > /out/output.log 2>&1
    fi
    list_monitors() { mapfile -t MONITORS < <(hyprctl monitors 2>/dev/null | awk '/^Monitor / { print $2 }'); (( ${#MONITORS[@]} == monitors )); }
    wait_for 10 list_monitors || { echo "no $monitors monitors: ${MONITORS[*]}" >&2; exit 2; }
    wait_for 20 all_shown a wall bar content || { echo "the first shell did not come up" >&2; exit 2; }
    sleep 0.5

    FAILS=()
    if [[ "$scenario" == pointer ]]; then
        pointer_scenario "$monitors"
        return
    fi
    if [[ "$scenario" == locked ]]; then
        locked_scenario "$monitors"
        return
    fi
    if [[ "$scenario" == colours ]]; then
        colours_scenario "$monitors"
        return
    fi

    # ── there ──
    run_switch b there
    local gone="$GONE" fade="$FADE" reason="$REASON" t0="$T0"
    local after_end=$(( $(now_ms) + 3000 ))
    # Wait for what the new shell is still bringing, as long as it could take.
    if (( ${#kinds[@]} )) && [[ "$scenario" != dies && -n "$t0" ]]; then
        wait_for $(( (t0 + 15000 - $(now_ms)) / 1000 + 1 )) all_shown b "${kinds[@]}"
    fi
    while (( $(now_ms) < after_end )); do sleep 0.1; done
    grim /out/there-after.png
    cp /tmp/shown-b /out/shown-b 2>/dev/null

    must_after b there
    # A rig that loaded with an error says so and goes after 4 s; the others wait
    # for their wallpaper as before.
    case "$scenario" in
        broken-lua|kept-dead)
            grep -q '^problem: .*hyprland.lua' /out/there-switch.log || FAILS+=("there: no problem line")
            [[ "$(hyprctl layers)" == *a-bar* ]] || FAILS+=("there: the old shell was stopped")
            [[ "$reason" == problem ]] || FAILS+=("there: faded by ${reason:-nothing}, not by the problem")
            [[ -n "$gone" && -n "$ACTIVE_AT" ]] && (( gone >= ACTIVE_AT + 4000 && gone < ACTIVE_AT + 6000 )) \
                || FAILS+=("there: the overlay went at ${gone:-never}, the switch ended at ${ACTIVE_AT:-never}") ;;
        bare)
            [[ "$reason" == stable && -n "$gone" ]] && (( gone < 4500 )) \
                || FAILS+=("there: a rig with no shell was covered until ${gone:-never}, ${reason:-no reason}") ;;
        low-wall)
            [[ "$reason" == wallpaper && -n "$gone" ]] && (( gone < 5500 )) \
                || FAILS+=("there: faded by ${reason:-nothing}, gone at ${gone:-never}") ;;
        plain|slow-wall|widgets|slow-bar|slow-content) [[ "$reason" == wallpaper ]] || FAILS+=("there: faded by $reason") ;;
        slow-all) [[ "$reason" == ceiling ]] || FAILS+=("there: faded by $reason") ;;
    esac
    if (( ! broken )); then
        ! grep -q '^problem: ' /out/there-switch.log || FAILS+=("there: a problem line for a good rig")
    fi
    local active keys own overlay
    active="$(head -1 "$HOME/.local/state/rigger/active")"
    keys="B $(bound 64 F9 F10)/2 A $(bound 64 F5 F6)/2"
    own="$(bound 65 D B)/2"
    overlay="$(overlay_up)"

    # ms after the switch's start, one per monitor, and the last of them all.
    local kind m t latest="" cells=()
    for kind in wall bar content; do
        local cell=()
        for m in "${MONITORS[@]}"; do
            t="$(awk -v k="$kind" -v m="$m" '$2 == k && $3 == m { print $1; exit }' /tmp/shown-b 2>/dev/null)"
            if [[ -n "$t" && -n "$t0" ]]; then
                t=$(( t - t0 ))
                [[ -n "$latest" ]] && (( latest >= t )) || latest=$t
                cell+=("$t")
            else
                cell+=("-")
            fi
        done
        cells+=("$(IFS=/; echo "${cell[*]}")")
    done
    local early="-"
    [[ -n "$latest" && -n "$gone" ]] && early=$(( latest - gone ))

    [[ "$scenario" != widgets || ( "$early" != - && "$early" -lt 0 ) ]] \
        || FAILS+=("there: the overlay went before the wallpaper came")

    # ── and back ──
    [[ "$scenario" == broken-lua ]] || : > /tmp/shown-a
    if [[ "$scenario" == kept-dead ]]; then
        # a's shell, left running behind the broken b, dies: going back starts it.
        pkill -f 'qs -c a$'
        shell_gone() { [[ "$(hyprctl layers)" != *a-wall* ]]; }
        wait_for 5 shell_gone || FAILS+=("back: the old shell did not die")
    fi
    run_switch a back
    must_after a back
    ! grep -q '^problem: ' /out/back-switch.log || FAILS+=("back: a problem line for a good rig")
    wait_for 10 all_shown a wall bar content || FAILS+=("back: the old shell did not come back")
    # b started nothing, so a's shell never left: nothing new to wait for.
    [[ "$scenario" != kept-dead || "$REASON" == wallpaper ]] || FAILS+=("back: faded by $REASON, not by the new wallpaper")
    if [[ "$scenario" == broken-lua ]]; then
        [[ "$(hyprctl layers)" == *a-bar* ]] || FAILS+=("back: the old shell is not there")
        [[ "$REASON" == stable && -n "$GONE" ]] && (( GONE < 4000 )) \
            || FAILS+=("back: the desktop was covered until ${GONE:-never}, ${REASON:-no reason}")
    fi
    [[ "$(bound 64 F5 F6)" == 2 && "$(bound 64 F9 F10)" == 0 ]] || FAILS+=("back: the keys are wrong")

    local must=ok IFS=';'
    (( ${#FAILS[@]} )) && must="FAIL ${FAILS[*]}"
    printf '%s\t' "$scenario" "$monitors" "$active" "$keys" "$own" "$overlay" \
        "${fade:--} ${reason:--}" "${gone:--}" "${cells[@]}" "$early" > /out/row
    printf '%s\n' "$must" >> /out/row
}

if [[ "${1:-}" == --inside ]]; then
    inside "$2" "$3"
    exit 0
fi

# ── outside ─────────────────────────────────────────────────────────────────

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
usage() { sed -n '2,/^set /p' "${BASH_SOURCE[0]}" | sed '$d; s/^# \?//' >&2; exit 2; }

out="" counts=(1 2) wanted=()
while (( $# )); do
    case "$1" in
        --monitors) [[ "${2:-}" == [12] ]] || usage; counts=("$2"); shift ;;
        --out)      [[ -n "${2:-}" ]] || usage; out="$2"; shift ;;
        -*)         usage ;;
        *)          [[ " ${SCENARIOS[*]} " == *" $1 "* ]] || usage; wanted+=("$1") ;;
    esac
    shift
done
(( ${#wanted[@]} )) || wanted=("${SCENARIOS[@]}")

for tool in bwrap kwin_wayland Hyprland qs grim python3; do
    command -v "$tool" > /dev/null || { echo "skip: $tool is not installed"; exit 0; }
done

[[ -n "$out" ]] || out="$(mktemp -d "${TMPDIR:-/tmp}/rigger-nested.XXXXXX")"
mkdir -p "$out" && out="$(cd "$out" && pwd)" || exit 2
echo "output: $out"

one() {
    local scenario="$1" monitors="$2" dir="$out/$1-$2"
    mkdir -p "$dir"
    rm -f "$dir/row"
    timeout 90 bwrap --unshare-all --die-with-parent --new-session --clearenv \
        --ro-bind /usr /usr --ro-bind /etc /etc \
        --symlink usr/bin /bin --symlink usr/lib /lib --symlink usr/lib /lib64 \
        --ro-bind /sys /sys --proc /proc --dev /dev --dev-bind-try /dev/dri /dev/dri \
        --ro-bind-try /var/cache/fontconfig /var/cache/fontconfig \
        --tmpfs /tmp --tmpfs /run --dir /tmp/home --dir /tmp/run \
        --ro-bind "$REPO" /src --bind "$dir" /out \
        --setenv HOME /tmp/home --setenv XDG_RUNTIME_DIR /tmp/run --setenv LANG C.UTF-8 \
        --setenv PATH /tmp/fake:/usr/bin --setenv RIGGER_CGROUPS /tmp/cgroups --setenv HYPRLAND_NO_SD_VARS 1 --setenv HYPRLAND_NO_SD_NOTIFY 1 \
        bash /src/tests/nested.sh --inside "$scenario" "$monitors" > "$dir/bench.log" 2>&1
}

start="$(now_ms)"
# The slow ones first, so that the last ones running are short.
order=()
for scenario in slow-all no-wall dies broken-lua kept-dead pointer locked slow-wall low-wall widgets bare slow-bar slow-content no-bar colours plain; do
    [[ " ${wanted[*]} " == *" $scenario "* ]] || continue
    for n in "${counts[@]}"; do order+=("$scenario $n"); done
done
running=0
for job in "${order[@]}"; do
    (( running < 6 )) || { wait -n; running=$((running - 1)); }
    # shellcheck disable=SC2086  # two words of our own
    one $job &
    running=$((running + 1))
done
wait

printf '\nms are counted from the start of the switch; a/b is monitor 1/2\n'
fmt='%-13s %-4s %-6s %-11s %-4s %-7s %-16s %-6s %-12s %-12s %-12s %-6s %s\n'
# shellcheck disable=SC2059
printf "$fmt" scenario mons active keys own overlay fade gone wall bar content early must-hold
failed=0
for scenario in "${SCENARIOS[@]}"; do
    for n in "${counts[@]}"; do
        [[ " ${wanted[*]} " == *" $scenario "* ]] || continue
        if [[ -f "$out/$scenario-$n/row" ]]; then
            IFS=$'\t' read -r -a row < "$out/$scenario-$n/row"
            # shellcheck disable=SC2059
            printf "$fmt" "${row[@]}"
            [[ "${row[-1]}" == ok ]] || failed=1
        else
            printf '%-13s %-4s FAIL the bench did not finish: %s\n' "$scenario" "$n" \
                "$(tail -n 1 "$out/$scenario-$n/bench.log")"
            failed=1
        fi
    done
done
echo "took $(( ($(now_ms) - start) / 1000 )) s"
exit $failed
