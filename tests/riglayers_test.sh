#!/usr/bin/env bash
# bin/riglayers reads the plain `hyprctl layers` text. The switcher compares its
# output between samples, so the format matters: this runs it against a fake
# hyprctl that prints a fixed sample (two monitors with background layers, our
# own overlay that must never be counted, and a monitor with no background layer).
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
while [ "$REPO" != / ] && [ ! -f "$REPO/rigs.conf.example" ]; do REPO="$(dirname "$REPO")"; done
[ -f "$REPO/rigs.conf.example" ] || { echo "FAIL: repo root not found"; exit 1; }

export LC_ALL=C   # sort order of the expected lines
failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin"

cat > "$TMP/bin/hyprctl" <<'FAKE'
#!/usr/bin/env bash
if [ "$1" = monitors ]; then
    printf 'Monitor eDP-1 (ID 0):\n\t2560x1440@144.06300 at 0x360\n\tscale: 1.33\n\ttransform: 0\n\tavailableModes: 640x480@60Hz\n'
    printf 'Monitor HDMI-A-1 (ID 1):\n\t1440x2560@144.00101 at 1920x0\n\tscale: 1.00\n\ttransform: 1\n'
    exit 0
fi
[ "$1" = layers ] || exit 1
printf 'Monitor eDP-1:\n'
printf '\tLayer level 0 (background):\n'
printf '\t\tLayer 563dcc999750: xywh: 0 360 1920 1080, a: 1, namespace: wallpaper-bg, pid: 619890\n'
printf '\t\tLayer 563dcc111111: xywh: 0 0 1920 1080, a: 1, namespace: extra-bg, pid: 619891\n'
printf '\tLayer level 1 (bottom):\n'
printf '\t\tLayer 563dcc777777: xywh: 0 360 1920 1080, a: 1, namespace: low-wall, pid: 619893\n'
printf '\t\tLayer 563dcc888888: xywh: 40 400 300 200, a: 1, namespace: clock, pid: 619893\n'
printf '\tLayer level 2 (top):\n'
printf '\t\tLayer 563dcc222222: xywh: 0 0 1920 40, a: 1, namespace: bar, pid: 619892\n'
printf '\tLayer level 3 (overlay):\n'
printf '\t\tLayer 563dcc333333: xywh: 0 0 1920 1080, a: 1, namespace: rigswitch, pid: 1\n'
printf 'Monitor HDMI-A-1:\n'
printf '\tLayer level 0 (background):\n'
printf '\t\tLayer 563dcc444444: xywh: 0 0 2560 1440, a: 1, namespace: wallpaper-bg, pid: 619890\n'
printf '\tLayer level 1 (bottom):\n'
printf '\t\tLayer 563dcc999999: xywh: 1920 0 2560 1440, a: 1, namespace: low-wall, pid: 619893\n'
printf '\tLayer level 2 (top):\n'
printf '\t\tLayer 563dcc555555: xywh: 0 0 2560 40, a: 1, namespace: bar, pid: 619892\n'
printf 'Monitor DP-2:\n'
printf '\tLayer level 0 (background):\n'
printf '\tLayer level 3 (overlay):\n'
printf '\t\tLayer 563dcc666666: xywh: 0 0 1920 1080, a: 1, namespace: rigswitch, pid: 1\n'
FAKE
chmod +x "$TMP/bin/hyprctl"

got="$(PATH="$TMP/bin:$PATH" bash "$REPO/bin/riglayers")"
want="HDMI-A-1 bar low-wall wallpaper-bg
eDP-1 bar clock extra-bg low-wall wallpaper-bg"
[ "$got" = "$want" ] && ok "default output: namespaces per output, sorted, rigswitch left out" \
    || { bad "default output"; printf '%s\n' "$got"; }

got="$(PATH="$TMP/bin:$PATH" bash "$REPO/bin/riglayers" --background)"
want="DP-2
HDMI-A-1 563dcc444444:619890 563dcc999999:619893:bottom
eDP-1 563dcc111111:619891 563dcc777777:619893:bottom 563dcc999750:619890"
[ "$got" = "$want" ] && ok "--background: level 0, and level 1 that fills the output (scaled, turned), not a clock" \
    || { bad "--background output"; printf '%s\n' "$got"; }

# Without hyprctl the probe prints nothing and still exits 0.
out="$(PATH="/nonexistent" "$BASH" "$REPO/bin/riglayers" --background; echo "rc=$?")"
[ "$out" = "rc=0" ] && ok "no hyprctl: empty answer, exit 0" || bad "no hyprctl: '$out'"

exit "$failed"
