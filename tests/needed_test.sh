#!/usr/bin/env bash
# What `rigger install` checks for is what install.sh has to bring: every command on
# that list comes from a package it asks for, or from one every Arch has.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

declare -A PACKAGE=(
    [hyprctl]=hyprland [lua]=lua [systemd-run]=systemd [systemctl]=systemd
    [notify-send]=libnotify [sha1sum]=coreutils [pgrep]=procps-ng
)

BASE="systemd coreutils"

tools="$(sed -n '/^cmd_install()/,/^}/s/^ *for tool in \(.*hyprctl.*\); do$/\1/p' "$REPO/bin/rigger")"
needed="$(sed -n 's/^NEEDED=(\(.*\))$/\1/p' "$REPO/install.sh" | tr ' ' '\n')"
[[ -n "$tools" && -n "$needed" ]] || bad "couldn't read the lists"

[[ " $tools " == *" pgrep "* ]] && ok "rigger install checks for pgrep" \
    || bad "rigger install doesn't check for pgrep"
for tool in $tools; do
    package="${PACKAGE[$tool]:-}"
    if [[ -z "$package" ]]; then
        bad "$tool: add its package to this test"
    elif grep -qx "$package" <<< "$needed"; then
        ok "$tool: install.sh asks for $package"
    elif [[ " $BASE " == *" $package "* ]]; then
        ok "$tool: $package is on every Arch"
    else
        bad "$tool: install.sh does not ask for $package"
    fi
done
exit $failed
