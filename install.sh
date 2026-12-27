#!/usr/bin/env bash
# Install or update rigger.
#
#   curl -fsSL https://raw.githubusercontent.com/shalyn42k/rigger/main/install.sh | bash
#   ~/.local/share/rigger/install.sh            (again, to update)
#
# Run from a clone, it installs that clone. Run from anywhere else (curl), it
# clones into ~/.local/share/rigger, or updates the clone already there.
#
# What it does, in order: checks the system, gets or updates the code, installs
# missing packages (asking first), puts `rigger` on PATH, asks where your rigs
# are on the first run, and hands over to `rigger install`.
#
# What it never does: run pacman without asking, throw away local changes in
# the clone, or touch a rigger installed from the AUR.
#
#   --yes        answer yes to every question (packages included) except logging out
#   --no-deps    don't install packages, only report the missing ones
#   --dir <dir>  where the clone lives (default ~/.local/share/rigger)
#
# RIGGER_REPO and RIGGER_BRANCH pick another source, RIGGER_TTY where answers
# are read from, RIGGER_LOGOUT_WAIT the seconds to wait for the session to end; the
# tests use them.
set -euo pipefail

# The braces run to the last line. bash reads all of it before it runs any of it:
# under `curl | bash` the script is stdin, and a program started half way (pacman,
# a rig's own code) would read the rest of it; a download that broke off would run
# as far as it came.
{

REPO_URL="${RIGGER_REPO:-https://github.com/shalyn42k/rigger.git}"
BRANCH="${RIGGER_BRANCH:-main}"
DIR="${XDG_DATA_HOME:-$HOME/.local/share}/rigger"
BIN_DIR="$HOME/.local/bin"
CONF="${XDG_CONFIG_HOME:-$HOME/.config}/rigger/rigs.conf"
YES=false
DEPS=true

# Packages rigger needs, and the one that only adds polish.
NEEDED=(hyprland lua quickshell libnotify procps-ng python-gobject gtk4 libadwaita git)
OPTIONAL=(grim)

# ── output ─────────────────────────────────────────────────────────────────

if [[ -t 1 ]]; then
    B=$'\e[1m' D=$'\e[2m' G=$'\e[32m' Y=$'\e[33m' R=$'\e[31m' C=$'\e[36m' N=$'\e[0m'
else
    B="" D="" G="" Y="" R="" C="" N=""
fi
step() { printf '\n%s==>%s %s%s%s\n' "$C" "$N" "$B" "$*" "$N"; }
info() { printf '    %s\n' "$*"; }
ok()   { printf '    %s✓%s %s\n' "$G" "$N" "$*"; }
warn() { printf '    %s!%s %s\n' "$Y" "$N" "$*"; }
die()  { printf '\n%serror:%s %s\n' "$R" "$N" "$*" >&2; exit 1; }

# Questions read the terminal, not stdin: under `curl | bash` stdin is the
# script itself. With no terminal at all, the default answer is taken.
# Opened once, on fd 3: reopening it per question would restart a file of
# answers from its first line every time. The braces keep 2>/dev/null to the
# open itself: on a bare `exec` it would silence stderr for the whole script.
TTY=""
{ exec 3< "${RIGGER_TTY:-/dev/tty}"; } 2>/dev/null && TTY=3 || true

ask() {  # <question> <default y|n>
    local answer
    if $YES; then return 0; fi
    if [[ -z "$TTY" ]]; then [[ "$2" == y ]]; return; fi
    printf '    %s [%s] ' "$1" "$([[ "$2" == y ]] && echo Y/n || echo y/N)"
    read -r answer <&3 || answer=""
    answer="${answer:-$2}"
    [[ "$answer" == [yY]* ]]
}

# pacman asks its own questions on stdin, which is a pipe under `curl | bash`: it
# gets the terminal, or nothing.
install_packages() {
    if [[ -n "$TTY" ]]; then
        sudo pacman -S "$@" <&3 || die "pacman failed"
    else
        sudo pacman -S "$@" < /dev/null || die "pacman failed"
    fi
}

prompt() {  # <question> → the answer on stdout, empty without a terminal
    local answer=""
    [[ -n "$TTY" ]] || return 0
    printf '    %s ' "$1" >&2
    read -r answer <&3 || answer=""
    printf '%s' "$answer"
}

# ── arguments ──────────────────────────────────────────────────────────────

while (( $# )); do
    case "$1" in
        --yes|-y)  YES=true ;;
        --no-deps) DEPS=false ;;
        --dir)     [[ -n "${2:-}" ]] || die "--dir needs a path"; DIR="$2"; shift ;;
        -h|--help) sed -n '2,/^set -e/{/^set -e/d;s/^# \{0,1\}//;p}' "${BASH_SOURCE[0]}" 2>/dev/null \
                       || echo "usage: install.sh [--yes] [--no-deps] [--dir <dir>]"
                   exit 0 ;;
        *)         die "unknown option: $1 (see --help)" ;;
    esac
    shift
done

# ── 1. the system ──────────────────────────────────────────────────────────

step "Checking the system"
(( EUID != 0 )) || die "run this as your own user, not root — it asks for sudo when it needs it"
command -v pacman >/dev/null || die "rigger needs Arch Linux (or a distro with pacman)"
ok "pacman found"

if pacman -Q rigger-git >/dev/null 2>&1 || pacman -Q rigger >/dev/null 2>&1; then
    warn "rigger is installed from the AUR — update it with your AUR helper"
    info "to finish setting it up, run: rigger install"
    exit 0
fi

# ── 2. the code ────────────────────────────────────────────────────────────

# Run from inside a clone: that clone is the install.
here="$(cd "$(dirname "${BASH_SOURCE[0]:-.}")" 2>/dev/null && pwd || true)"
if [[ -n "$here" && -f "$here/lib/root.sh" && -x "$here/bin/rigger" ]]; then
    DIR="$here"
fi

if [[ -d "$DIR/.git" ]]; then
    step "Updating rigger in $DIR"
    command -v git >/dev/null || die "git is missing — sudo pacman -S git"
    if [[ -n "$(git -C "$DIR" status --porcelain --untracked-files=no)" ]]; then
        warn "the clone has local changes, so it was left as it is"
        info "commit or stash them and run again to update"
    elif ! git -C "$DIR" symbolic-ref -q HEAD >/dev/null; then
        warn "the clone isn't on a branch, so it was left as it is"
    elif ! git -C "$DIR" rev-parse -q --verify '@{upstream}' >/dev/null 2>&1; then
        # A local branch: nothing to pull it from. Not a failure; it's yours.
        ok "on local branch $(git -C "$DIR" branch --show-current) — nothing to update from, kept as it is"
    else
        old="$(git -C "$DIR" rev-parse HEAD)"
        if git -C "$DIR" pull -q --ff-only 2>/dev/null; then
            new="$(git -C "$DIR" rev-parse HEAD)"
            if [[ "$old" == "$new" ]]; then
                ok "already up to date"
            else
                ok "updated:"
                # Not `| head`: under pipefail that ends the whole script.
                git -C "$DIR" log -n 20 --format="      %s" "$old..$new"
                count="$(git -C "$DIR" rev-list --count "$old..$new")"
                (( count <= 20 )) || info "  … and $(( count - 20 )) more"
            fi
        else
            warn "couldn't fast-forward (offline, or the branch diverged) — kept the current version"
        fi
    fi
elif [[ -e "$DIR" ]]; then
    die "$DIR exists and isn't a rigger clone — move it aside or pick another place with --dir"
else
    step "Downloading rigger into $DIR"
    if ! command -v git >/dev/null; then
        info "needed:      git"
        if $DEPS && ask "Install them with sudo pacman?" y; then
            flags=(--needed)
            $YES && flags+=(--noconfirm)
            install_packages "${flags[@]}" git
        else
            die "git is missing — sudo pacman -S git"
        fi
    fi
    mkdir -p "$(dirname "$DIR")"
    # git counts on stderr; into a file or a pipe its counting is only noise.
    quiet=-q
    [[ -t 2 ]] && quiet=--progress
    git clone "$quiet" --branch "$BRANCH" "$REPO_URL" "$DIR" || die "couldn't clone $REPO_URL"
    ok "downloaded"
fi
version="$(git -C "$DIR" describe --tags --always 2>/dev/null || echo unknown)"
info "${D}version $version${N}"

# ── 3. packages ────────────────────────────────────────────────────────────

step "Checking packages"
# pacman -T prints the ones that aren't installed and is silent otherwise.
mapfile -t missing < <(pacman -T "${NEEDED[@]}" 2>/dev/null || true)
mapfile -t extra   < <(pacman -T "${OPTIONAL[@]}" 2>/dev/null || true)

if (( ${#missing[@]} + ${#extra[@]} == 0 )); then
    ok "everything is installed"
else
    (( ${#missing[@]} )) && info "needed:      ${missing[*]}"
    (( ${#extra[@]} ))   && info "recommended: ${extra[*]} ${D}(the old desktop stays on screen during a switch)${N}"
    if $DEPS && ask "Install them with sudo pacman?" y; then
        flags=(--needed)
        $YES && flags+=(--noconfirm)
        install_packages "${flags[@]}" "${missing[@]}" "${extra[@]}"
        ok "installed"
    elif (( ${#missing[@]} )); then
        die "rigger can't run without: ${missing[*]}"
    else
        warn "skipped ${extra[*]} — rigger works without it"
    fi
fi

# ── 4. the command ─────────────────────────────────────────────────────────

step "Adding the rigger command"
mkdir -p "$BIN_DIR"
link="$BIN_DIR/rigger"
if [[ -e "$link" && ! -L "$link" ]]; then
    warn "$link is a file that isn't rigger's — left it alone"
else
    ln -sfn "$DIR/bin/rigger" "$link"
    ok "$link"
fi
RIGGER="$DIR/bin/rigger"
# What to call the command in what is said below: by name only when that works.
# The shell's files are the user's: the line is shown, never written.
command_name=rigger
case ":$PATH:" in
    *":$BIN_DIR:"*) ;;
    *)  command_name="$link"
        [[ -L "$link" ]] || command_name="$RIGGER"
        warn "$BIN_DIR isn't on your PATH. To run 'rigger' by name:"
        path_line='export PATH="$HOME/.local/bin:$PATH"'
        shell="${SHELL:-}"
        case "${shell##*/}" in
            bash) info "add this line to ~/.bashrc:  $path_line" ;;
            zsh)  info "add this line to ~/.zshrc:  $path_line" ;;
            fish) info "run this once:  fish_add_path ~/.local/bin" ;;
            *)    info "add this line to your shell's startup file:  $path_line" ;;
        esac ;;
esac

# ── 5. your rigs (first run) ───────────────────────────────────────────────

rigs_known() { [[ "$("$RIGGER" rigs list 2>/dev/null || echo '[]')" != "[]" ]]; }

if [[ ! -f "$CONF" ]] || ! rigs_known; then
    step "Telling rigger where your rigs are"
    info "A rig is a folder with a Hyprland lua config inside: someone's"
    info "dotfiles, or your own. Give one rig, or a folder that holds several."
    while :; do
        path="$(prompt "Folder (Enter to finish):")"
        [[ -n "$path" ]] || break
        path="${path/#\~/$HOME}"
        if [[ ! -d "$path" ]]; then
            warn "no such folder: $path"
            continue
        fi
        path="$(cd "$path" && pwd)"
        # One rig: the registry knows how to add it and says why it can't.
        # The name is on stdout; what rigger did, or why not, on stderr. An older
        # rigger (a clone that couldn't be updated) gives only the name.
        code=0
        said="$(mktemp)"
        out="$(RIGGER_INSTALLING=1 "$RIGGER" rigs add "$path" 2>"$said")" || code=$?
        msg="$(cat "$said")"
        rm -f -- "${said:?}"
        if (( code == 0 )); then
            [[ -n "$msg" ]] || msg="added rig: $out"
            ok "${msg%%$'\n'*}"
            if [[ "$msg" == *$'\n'* ]]; then
                while IFS= read -r line; do info "$line"; done <<< "${msg#*$'\n'}"
            fi
            continue
        fi
        out="$msg"
        # The running config that couldn't be taken: a `rigs =` line would
        # bring it in anyway.
        if (( code == 3 )) || [[ "$out" == "rigger: couldn't copy your config"* ]]; then
            warn "${out%%$'\n'*}"
            if [[ "$out" == *$'\n'* ]]; then
                while IFS= read -r line; do info "$line"; done <<< "${out#*$'\n'}"
            fi
            continue
        fi
        # Not a rig itself; maybe a folder of rigs. Keep the line only if it
        # brought at least one rig in.
        mkdir -p "$(dirname "$CONF")"
        [[ -f "$CONF" ]] || echo "# The list of your rigs: a folder of rigs, or one rig under a name you choose." > "$CONF"
        before="$("$RIGGER" rigs list 2>/dev/null || echo '[]')"
        cp "$CONF" "$CONF.bak.$$"
        printf 'rigs = %s\n' "$path" >> "$CONF"
        if [[ "$("$RIGGER" rigs list 2>/dev/null || echo '[]')" != "$before" ]]; then
            rm -f "$CONF.bak.$$"
            ok "added every rig inside $path"
        else
            mv "$CONF.bak.$$" "$CONF"
            warn "no rig found in $path"
            info "${D}$out${N}"
        fi
    done
fi

# ── 6. rigger's own install ────────────────────────────────────────────────

step "Setting rigger up"
if ! rigs_known; then
    "$RIGGER" install >/dev/null 2>&1 || true   # creates rigs.conf if it's missing
    warn "no rigs yet — list them in $CONF and run: $command_name install"
    exit 0
fi
# Its closing words, from "done." on, are said below, once, in the installer's.
# sed reads to the end: with `q` rigger would write into a closed pipe and fail.
hyprland="${XDG_CONFIG_HOME:-$HOME/.config}/hypr/hyprland.lua"
was_on=false
[[ "$(readlink -- "$hyprland" 2>/dev/null)" == */hypr-shared/entry.lua ]] && was_on=true
"$RIGGER" install | sed '/^$/d;/^done\./,$d;s/^/    /'

if [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]] && [[ -n "${old:-}" ]]; then
    printf '\n%sDone.%s Updates apply on your next login.\n' "$G$B" "$N"
else
    printf '\n%sDone.%s Log out and back in, then:\n' "$G$B" "$N"
fi
printf '    %sSUPER + SHIFT + D%s  switch rigs\n' "$B" "$N"
printf '    %sSUPER + SHIFT + B%s  settings\n' "$B" "$N"
printf 'Another rig: %s rigs add <folder>\n' "$command_name"
[[ "$command_name" == rigger ]] || printf 'The rigger command, until it is on your PATH: %s\n' "$command_name"

# git replaces entry.lua; Hyprland can read in between, say on the screen that it
# can't open hyprland.lua, and stop watching the file, so the error stays. One
# reload clears it. Also when nothing new came: a second run must clear it too.
if [[ -n "${old:-}" && -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" && "$hyprland" -ef "$DIR/.config/hypr-shared/entry.lua" ]]; then
    # Into a variable, not a pipe: under pipefail a grep that leaves early fails.
    errors="$(hyprctl configerrors 2>/dev/null || true)"
    if [[ "$errors" == *hyprland.lua* ]]; then hyprctl reload >/dev/null 2>&1 || true; fi
fi

# ── 7. the first login ─────────────────────────────────────────────────────

# Until then Hyprland runs the config it started with, and rigger works by half.
# Not with --yes: that is a yes to packages, not to closing every window.
log_out() {
    if command -v uwsm >/dev/null && uwsm check is-active >/dev/null 2>&1; then
        uwsm stop
    # A session started on a hyprland.conf knows the older word only.
    elif [[ "$(hyprctl dispatch 'hl.dsp.exit()' 2>&1)" != ok ]]; then
        hyprctl dispatch exit
    fi
}
if ! $was_on && ! $YES && [[ -n "$TTY" && -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
    printf '\n    Rigger starts at your next login. Save what you have open: every window closes.\n'
    if ask "Log out now?" n; then
        log_out >/dev/null 2>&1 || true
        # It may say ok and stay. When it works, this terminal closes first.
        sleep "${RIGGER_LOGOUT_WAIT:-3}"
        if hyprctl version >/dev/null 2>&1; then warn "you are still logged in: log out yourself"; fi
    else
        info "Not now, then. Its keys work after you log out and back in."
    fi
fi
exit 0
}
