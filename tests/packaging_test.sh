#!/usr/bin/env bash
# What `rigger install` checks for is what the package has to pull in: every
# command on that list comes from a package in depends.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

declare -A PACKAGE=(
    [hyprctl]=hyprland [lua]=lua [systemd-run]=systemd [systemctl]=systemd
    [notify-send]=libnotify [sha1sum]=coreutils [pgrep]=procps-ng
)

tools="$(sed -n '/^cmd_install()/,/^}/s/^ *for tool in \(.*hyprctl.*\); do$/\1/p' "$REPO/bin/rigger")"
depends="$(sed -n '/^depends=(/,/^)/s/^ *.\([a-z0-9-]*\).$/\1/p' "$REPO/packaging/aur/PKGBUILD")"
needed="$(sed -n 's/^NEEDED=(\(.*\))$/\1/p' "$REPO/install.sh" | tr ' ' '\n')"
[[ -n "$tools" && -n "$depends" && -n "$needed" ]] || bad "couldn't read the lists"

[[ " $tools " == *" pgrep "* ]] && ok "rigger install checks for pgrep" \
    || bad "rigger install doesn't check for pgrep"
for tool in $tools; do
    package="${PACKAGE[$tool]:-}"
    if [[ -z "$package" ]]; then
        bad "$tool: add its package to this test"
    elif grep -qx "$package" <<< "$depends"; then
        ok "$tool: $package is in depends"
    else
        bad "$tool: $package is not in depends"
    fi
done
grep -qx procps-ng <<< "$needed" && ok "install.sh asks for procps-ng" \
    || bad "install.sh doesn't ask for procps-ng"

exit $failed
