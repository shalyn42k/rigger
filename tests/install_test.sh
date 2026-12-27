#!/usr/bin/env bash
# install.sh, end to end, in a sandbox.
#
# pacman and sudo are fakes on PATH: a test that installed packages, or asked
# the real pacman what's installed, would depend on the machine it runs on. The
# code comes from a throwaway clone of this repo, so an "update" is a commit
# made here, and nothing reaches the network.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

export HOME="$TMP/home"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_STATE_HOME="$HOME/.local/state"
export XDG_DATA_HOME="$HOME/.local/share"
unset HYPRLAND_INSTANCE_SIGNATURE
mkdir -p "$HOME"

# ── fakes ───────────────────────────────────────────────────────────────────
mkdir -p "$TMP/fakebin"
cat > "$TMP/fakebin/pacman" <<'EOF'
#!/usr/bin/env bash
case "$1" in
    -Q) [[ -n "${FAKE_AUR:-}" && "$2" == "$FAKE_AUR" ]] ;;
    -T) shift; for p; do [[ " ${FAKE_MISSING:-} " == *" $p "* ]] && echo "$p"; done; exit 0 ;;
    *)  exit 0 ;;
esac
EOF
cat > "$TMP/fakebin/sudo" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$TMP/sudo.log"
EOF
chmod +x "$TMP/fakebin/"*
export PATH="$TMP/fakebin:$PATH"

# ── the source: a clone of this repo with install.sh as it is now ───────────
git clone -q "$REPO" "$TMP/src"
cp "$REPO/install.sh" "$TMP/src/install.sh"
cp -a "$REPO/bin/." "$TMP/src/bin/"
cp -a "$REPO/lib/." "$TMP/src/lib/"
git -C "$TMP/src" -c user.name=t -c user.email=t@t add install.sh bin lib
git -C "$TMP/src" -c user.name=t -c user.email=t@t commit -qm "test: the code as it is" --allow-empty
export RIGGER_REPO="$TMP/src"
export RIGGER_BRANCH="$(git -C "$TMP/src" branch --show-current)"

# What curl would leave: the script alone, outside any clone.
mkdir -p "$TMP/get"
cp "$REPO/install.sh" "$TMP/get/install.sh"
CLONE="$XDG_DATA_HOME/rigger"

# Rigs: a folder of two, and one standing alone.
for r in alpha beta; do mkdir -p "$TMP/rigs/$r/hypr"; : > "$TMP/rigs/$r/hypr/hyprland.lua"; done
mkdir -p "$TMP/solo/hypr"; : > "$TMP/solo/hypr/hyprland.lua"
mkdir -p "$TMP/empty"

answers() { printf '%s\n' "$@" > "$TMP/answers"; export RIGGER_TTY="$TMP/answers"; }
run() { bash "$TMP/get/install.sh" "$@" < /dev/null 2>&1; }

# ── a rigger from the AUR is left alone ─────────────────────────────────────
answers ""
out="$(FAKE_AUR=rigger-git run)"; code=$?
[[ $code == 0 && "$out" == *"from the AUR"* ]] && ok "an AUR install is pointed at the AUR helper" || bad "aur: $code $out"
[[ ! -e "$CLONE" ]] && ok "and nothing is cloned" || bad "aur: cloned anyway"

# ── a missing needed package, with --no-deps, stops the install ─────────────
out="$(FAKE_MISSING="quickshell" run --no-deps)"; code=$?
[[ $code != 0 && "$out" == *"can't run without: quickshell"* ]] && ok "a missing needed package stops it" || bad "missing: $code $out"
[[ ! -f "$TMP/sudo.log" ]] && ok "and --no-deps never calls sudo" || bad "no-deps called sudo: $(cat "$TMP/sudo.log")"
rm -rf "$CLONE"

# ── first install: clone, command, rigs asked for, rigger install ───────────
answers "$TMP/nowhere" "$TMP/empty" "$TMP/rigs" "$TMP/solo" ""
out="$(FAKE_MISSING="grim" run --no-deps)"; code=$?
[[ $code == 0 ]] && ok "a first install succeeds" || bad "first install: $code $out"
[[ -d "$CLONE/.git" ]] && ok "the code is cloned into ~/.local/share/rigger" || bad "no clone at $CLONE"
[[ "$(readlink "$HOME/.local/bin/rigger")" == "$CLONE/bin/rigger" ]] \
    && ok "rigger is linked into ~/.local/bin" || bad "link: $(readlink "$HOME/.local/bin/rigger")"
[[ "$out" == *"no such folder: $TMP/nowhere"* ]] && ok "a missing folder is refused" || bad "nowhere: $out"
[[ "$out" == *"no rig found in $TMP/empty"* ]] && ok "a folder without rigs is refused" || bad "empty: $out"
grep -q "$TMP/empty" "$XDG_CONFIG_HOME/rigger/rigs.conf" \
    && bad "the refused folder stayed in rigs.conf" || ok "and isn't left in rigs.conf"
[[ "$out" == *"added every rig inside $TMP/rigs"* ]] && ok "a folder of rigs is added" || bad "folder: $out"
[[ "$out" == *'added the rig "solo"'* ]] && ok "a single rig is added" || bad "solo: $out"
names="$("$CLONE/bin/rigger" rigs list)"
[[ "$names" == *alpha* && "$names" == *beta* && "$names" == *solo* ]] \
    && ok "rigger sees all three" || bad "rigs list: $names"
[[ -n "$(head -1 "$XDG_STATE_HOME/rigger/active" 2>/dev/null)" ]] \
    && ok "rigger install ran and picked a rig" || bad "no active rig; $out"
[[ "$out" == *"recommended: grim"* && "$out" == *"skipped grim"* ]] \
    && ok "a missing optional package is only a note" || bad "grim: $out"

# ── run again: an update, with what changed ─────────────────────────────────
git -C "$TMP/src" -c user.name=t -c user.email=t@t commit -qm "feat: something new" --allow-empty
answers ""
out="$(run)"; code=$?
[[ $code == 0 && "$out" == *"updated:"*"feat: something new"* ]] \
    && ok "a second run updates and lists what's new" || bad "update: $code $out"
[[ "$out" != *"where your rigs are"* ]] && ok "and doesn't ask for rigs again" || bad "asked again: $out"
out="$(run)"
[[ "$out" == *"already up to date"* ]] && ok "a third run has nothing to do" || bad "uptodate: $out"

# ── an error an update left on the screen is cleared, and only that ────────
# git replaces entry.lua; Hyprland reads in between, says it can't open
# hyprland.lua and stops watching. One reload clears it.
cat > "$TMP/fakebin/hyprctl" <<EOF
#!/usr/bin/env bash
echo "\$1" >> "$TMP/hyprctl.log"
case "\$1" in
    configerrors) printf '%s\n' "\${FAKE_ERRORS:-}" ;;
    reload) exit "\${FAKE_RELOAD_RC:-0}" ;;
esac
EOF
chmod +x "$TMP/fakebin/hyprctl"
reloads() { grep -c '^reload$' "$TMP/hyprctl.log" 2>/dev/null || true; }
on_screen="Config error: cannot open $XDG_CONFIG_HOME/hypr/hyprland.lua"
live() {  # [errors]: install.sh inside a session; sets out, code
    : > "$TMP/hyprctl.log"
    out="$(HYPRLAND_INSTANCE_SIGNATURE=test FAKE_ERRORS="${1:-}" run)"; code=$?
}
live "$on_screen"
[[ $code == 0 && "$(reloads)" == 1 ]] && ok "the error on the screen: one reload, even with nothing new" || bad "reload: $code $(reloads) $out"
live ""
[[ "$(reloads)" == 0 ]] && ok "no error: no reload" || bad "reloaded: $(reloads)"
live "Config error in ~/.config/hypr/colors.conf: nope"
[[ "$(reloads)" == 0 ]] && ok "another file's error: no reload" || bad "reloaded: $(reloads)"
: > "$TMP/hyprctl.log"; out="$(FAKE_ERRORS="$on_screen" run)"
[[ "$(reloads)" == 0 ]] && ok "outside a session: no reload" || bad "reloaded: $(reloads)"
FAKE_RELOAD_RC=1; export FAKE_RELOAD_RC; live "$on_screen"; unset FAKE_RELOAD_RC
[[ $code == 0 && "$out" == *"Done."* ]] && ok "a reload that fails: the update is done all the same" || bad "failed reload: $code $out"
# A first install has no error of ours to clear.
: > "$TMP/hyprctl.log"
out="$(HYPRLAND_INSTANCE_SIGNATURE=test FAKE_ERRORS="$on_screen" run --dir "$TMP/fresh-clone")"
[[ -d "$TMP/fresh-clone/.git" && "$(reloads)" == 0 ]] && ok "a fresh clone: no reload" || bad "fresh: $(reloads) $out"
run --dir "$CLONE" > /dev/null

# Far behind: `git log | head` under pipefail ended the installer half way, with
# the code updated and nothing after it done.
( cd "$TMP/src"; export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  tree="$(git rev-parse 'HEAD^{tree}')"; at="$(git rev-parse HEAD)"
  for i in $(seq 400); do at="$(git commit-tree "$tree" -p "$at" -m "feat: number $i, with a subject long enough to fill the pipe a little sooner than a short one would")"; done
  git reset -q --hard "$at" )
out="$(run)"; code=$?
[[ $code == 0 && "$out" == *"feat: number 400,"* && "$out" == *"Setting rigger up"* ]] \
    && ok "an update over 400 commits runs to its end" || bad "far behind: $code $(tail -3 <<< "$out")"
[[ "$out" == *"and 380 more"* && "$out" != *"number 380,"* ]] && ok "and lists the last twenty" || bad "list: $(grep -c number <<< "$out")"

# ── local changes in the clone are never thrown away ────────────────────────
echo "# mine" >> "$CLONE/README.md"
git -C "$TMP/src" -c user.name=t -c user.email=t@t commit -qm "feat: later" --allow-empty
out="$(run)"; code=$?
[[ "$out" == *"local changes"* ]] && ok "a dirty clone isn't updated" || bad "dirty: $out"
[[ "$(tail -1 "$CLONE/README.md")" == "# mine" ]] && ok "and the change is still there" || bad "change lost"

# ── a local branch with no upstream is kept, and said so plainly ────────────
git -C "$CLONE" stash -q
git -C "$CLONE" switch -q -c mywork
out="$(run)"; code=$?
[[ $code == 0 && "$out" == *"on local branch mywork"* && "$out" != *"couldn't fast-forward"* ]] \
    && ok "a branch without upstream is kept, not reported as a failure" || bad "no upstream: $code $out"
git -C "$CLONE" switch -q "$RIGGER_BRANCH"

# ── --yes installs what's missing without asking ────────────────────────────
rm -f "$TMP/sudo.log"
out="$(FAKE_MISSING="lua grim" run --yes)"; code=$?
[[ "$(cat "$TMP/sudo.log" 2>/dev/null)" == "pacman -S --needed --noconfirm lua grim" ]] \
    && ok "--yes installs the missing packages" || bad "yes: $(cat "$TMP/sudo.log" 2>/dev/null) / $out"

# ── someone else's ~/.local/bin/rigger is left alone ────────────────────────
rm -f "$HOME/.local/bin/rigger"; echo "not ours" > "$HOME/.local/bin/rigger"
out="$(run)"
[[ "$(cat "$HOME/.local/bin/rigger")" == "not ours" && "$out" == *"left it alone"* ]] \
    && ok "a foreign ~/.local/bin/rigger isn't replaced" || bad "foreign: $out"

# ── the running config: a copy is taken and added ───────────────────────────
fresh() {  # <name>: another HOME, with its own ~/.config/hypr
    export HOME="$TMP/$1"
    export XDG_CONFIG_HOME="$HOME/.config" XDG_STATE_HOME="$HOME/.local/state" XDG_DATA_HOME="$HOME/.local/share"
    mkdir -p "$XDG_CONFIG_HOME/hypr"; : > "$XDG_CONFIG_HOME/hypr/hyprland.lua"
}
fresh home2
answers "$XDG_CONFIG_HOME/hypr" "$XDG_CONFIG_HOME" "$TMP/solo" ""
out="$(run --no-deps)"; code=$?
[[ $code == 0 ]] && ok "an install that adopts the running config succeeds" || bad "own: $code $out"
[[ "$out" == *"copied your config to ~/.local/share/rigger-rigs/my/hypr"*"edit it there"*'added the rig "my"'* ]] \
    && ok "it says where the copy is, and that it is a rig now" || bad "own message: $out"
[[ "$out" == *'already the rig "my"'* ]] && ok "~/.config answers with the same rig" || bad "twice: $out"
[[ "$out" != *"when your rigs are added"* && "$out" != *"rigger check my"* && "$out" == *"rigger check solo"* ]] \
    && ok "no advice to do what the installer does next, or to check one's own config" || bad "advice: $out"
! grep -q '^rigs = ' "$XDG_CONFIG_HOME/rigger/rigs.conf" \
    && ok "neither becomes a rigs = line" || bad "a rigs = line: $(cat "$XDG_CONFIG_HOME/rigger/rigs.conf")"
[[ "$out" == *'added the rig "solo"'* ]] && ok "the good rig after them is added" || bad "own solo: $out"

# ── a config that can't be copied doesn't come in as a `rigs =` line ────────
fresh home3
ln -s nowhere "$XDG_CONFIG_HOME/hypr/broken"
answers "$XDG_CONFIG_HOME" "$TMP/solo" ""
out="$(run --no-deps)"; code=$?
[[ $code == 0 && "$out" == *"couldn't copy your config"*"broken"* ]] \
    && ok "a failed copy is said, and the installer goes on" || bad "dangling: $code $out"
! grep -q '^rigs = ' "$XDG_CONFIG_HOME/rigger/rigs.conf" \
    && ok "and no rigs = line" || bad "a rigs = line: $(cat "$XDG_CONFIG_HOME/rigger/rigs.conf")"

fresh home4; rm "$XDG_CONFIG_HOME/hypr/hyprland.lua"
answers "$XDG_CONFIG_HOME/hypr" "$TMP/solo" ""
out="$(run --no-deps)"; code=$?
[[ $code == 0 && "$out" == *"no hyprland.lua in it"* ]] \
    && ok "a refused config is said, and the installer goes on" || bad "refused: $code $out"
! grep -q '^rigs = ' "$XDG_CONFIG_HOME/rigger/rigs.conf" \
    && ok "and no rigs = line for it" || bad "a rigs = line: $(cat "$XDG_CONFIG_HOME/rigger/rigs.conf")"

# ── curl | bash: the packages step reads its own stdin ─────────────────────
# pacman asks on stdin, which is this script when it comes through a pipe. It ate
# the rest, and the run ended after "installed" with exit 0 and nothing set up.
mkdir -p "$TMP/eatsudo"
cat > "$TMP/eatsudo/sudo" <<EOF
#!/usr/bin/env bash
cat > "$TMP/eaten"
EOF
chmod +x "$TMP/eatsudo/sudo"
rm -rf "$TMP/piped-clone"
printf 'y\n\n' > "$TMP/piped-answers"
out="$(export PATH="$TMP/eatsudo:$PATH" FAKE_MISSING=lua RIGGER_TTY="$TMP/piped-answers"; cd "$TMP"
    bash -s -- --dir "$TMP/piped-clone" < "$TMP/get/install.sh" 2>&1)"; code=$?
[[ $code == 0 && "$out" == *"Setting rigger up"* ]] && ok "piped: the run goes on after the packages" || bad "piped: $code ${out: -300}"
[[ "$(cat "$TMP/eaten" 2>/dev/null)" != *rigger* ]] && ok "and pacman is given none of the script" || bad "eaten: $(wc -c < "$TMP/eaten") bytes"

# A download that broke off runs nothing at all.
head -c 9000 "$TMP/get/install.sh" > "$TMP/half.sh"; rm -rf "$TMP/half-clone"
bash -s -- --yes --no-deps --dir "$TMP/half-clone" < "$TMP/half.sh" >"$TMP/half.out" 2>&1; code=$?
[[ $code != 0 && ! -e "$TMP/half-clone" ]] && ! grep -q "Checking the system" "$TMP/half.out" \
    && ok "half a script does nothing" || bad "half a script: $code $(head -3 "$TMP/half.out")"

# ── no git: asked for like any other package, before the clone ──────────────
# A PATH with everything but git on it; the fake sudo "installs" it.
realgit="$(command -v git)"
mkdir -p "$TMP/nogit"
for f in /usr/bin/*; do [[ "${f##*/}" == git* ]] || ln -s "$f" "$TMP/nogit/${f##*/}"; done
mkdir -p "$TMP/gitsudo"
cat > "$TMP/gitsudo/sudo" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$TMP/sudo.log"
# pacman reads its own questions from stdin, to the end of what is there.
cat > /dev/null
ln -sf "$realgit" "$TMP/nogit/git"
EOF
chmod +x "$TMP/gitsudo/sudo"
nogit() {  # [args]: install.sh with no git, piped into bash as curl does it
    rm -f "$TMP/nogit/git" "$TMP/sudo.log"; rm -rf "$TMP/nogit-clone"
    out="$(export PATH="$TMP/gitsudo:$TMP/fakebin:$TMP/nogit"; cd "$TMP"    # not from inside a clone
           cat "$TMP/get/install.sh" | bash -s -- --dir "$TMP/nogit-clone" "$@" 2>&1)"; code=$?
}
# The rest of the install writes into HOME: one of its own.
kept_home="$HOME"
export HOME="$TMP/nogit-home" XDG_CONFIG_HOME="$TMP/nogit-home/.config" \
       XDG_STATE_HOME="$TMP/nogit-home/.local/state" XDG_DATA_HOME="$TMP/nogit-home/.local/share"
mkdir -p "$HOME"

answers y ""
nogit
[[ $code == 0 && -d "$TMP/nogit-clone/.git" ]] && ok "no git, yes: installed, then cloned" || bad "no git yes: $code $out"
[[ "$(cat "$TMP/sudo.log" 2>/dev/null)" == "pacman -S --needed git" ]] && ok "with sudo pacman -S --needed git" || bad "sudo: $(cat "$TMP/sudo.log" 2>/dev/null)"
[[ "$out" == *"no rigs yet"* ]] && ok "and the rest of a piped script still runs" || bad "cut short: $out"
answers n
nogit
[[ $code != 0 && "$out" == *"git is missing — sudo pacman -S git"* ]] && ok "no git, no: the error says how" || bad "no git no: $code $out"
[[ ! -f "$TMP/sudo.log" && ! -e "$TMP/nogit-clone" ]] && ok "and nothing is run or cloned" || bad "it went on"
answers y
nogit --no-deps
[[ $code != 0 && "$out" == *"git is missing"* && ! -f "$TMP/sudo.log" ]] && ok "no git, --no-deps: the error, no sudo" || bad "no-deps: $code $out"
export HOME="$kept_home" XDG_CONFIG_HOME="$kept_home/.config" \
       XDG_STATE_HOME="$kept_home/.local/state" XDG_DATA_HOME="$kept_home/.local/share"

# ── ~/.local/bin not on PATH: how to add it, never done for the user ────────
fresh home5
rcs() { find "$HOME" -maxdepth 3 \( -name '.bashrc' -o -name '.zshrc' -o -name 'config.fish' \) | wc -l; }
line='export PATH="$HOME/.local/bin:$PATH"'
for shell in bash zsh fish; do
    case $shell in
        bash) want="add this line to ~/.bashrc:  $line" ;;
        zsh)  want="add this line to ~/.zshrc:  $line" ;;
        fish) want="run this once:  fish_add_path ~/.local/bin" ;;
    esac
    answers ""
    export SHELL="/usr/bin/$shell"
    out="$(run --no-deps)"
    [[ "$out" == *"$want"* ]] && ok "$shell: the line for its PATH" || bad "$shell: $out"
    [[ "$(tail -n 1 <<< "$out")" == *"$HOME/.local/bin/rigger install" ]] \
        && ok "$shell, no rigs: the last line has the full path" || bad "$shell last line: $(tail -n 1 <<< "$out")"
done
[[ "$(rcs)" == 0 ]] && ok "no rc file is written" || bad "written: $(find "$HOME" -name '.*rc')"
answers "$TMP/solo" ""
out="$(run --no-deps)"
[[ "$(tail -n 1 <<< "$out")" == *"$HOME/.local/bin/rigger"* ]] \
    && ok "installed: the last line names the command by its path" || bad "last line: $(tail -n 3 <<< "$out")"
out="$(export PATH="$HOME/.local/bin:$PATH"; run --no-deps)"
[[ "$out" != *"on your PATH"* && "$(tail -n 1 <<< "$out")" != *".local/bin"* ]] \
    && ok "on PATH: nothing about it" || bad "on PATH: $out"

# ── said at the end, and about a rigger that was there before ───────────────
[[ "$(tail -n 1 <<< "$(export PATH="$HOME/.local/bin:$PATH"; run --no-deps)")" == "Another rig: rigger rigs add <folder>" ]] \
    && ok "the last line is how to add a rig" || bad "last line"
here="$XDG_DATA_HOME/rigger"
out="$("$here/bin/rigger" install 2>&1)"; code=$?
[[ $code == 0 && "$out" == *"set up already, from ~/"*"at your next login"* && "$out" != *"Log out"* ]] \
    && ok "a second install says it was set up already" || bad "again: $out"
git clone -q "$here" "$HOME/second copy"
out="$("$HOME/second copy/bin/rigger" install 2>&1)"
[[ "$out" == *"was running from ~/.local/share/rigger; from now on it runs from ~/'second copy'"* ]] \
    && ok "another copy says which one ran and which one runs now" || bad "second copy: $out"
mv "$HOME/second copy" "$HOME/third"
out="$("$here/bin/rigger" install 2>&1)"
[[ "$out" == *"set up from ~/'second copy', which is gone; from now on it runs from ~/.local/share/rigger"* ]] \
    && ok "a copy that is gone is named too" || bad "gone copy: $out"

# ── the download shows how far it is, on a terminal only ────────────────────
real_git="$(command -v git)"
cat > "$TMP/fakebin/git" <<EOF
#!/usr/bin/env bash
[[ "\$1" != clone ]] || echo "\$*" >> "$TMP/git.log"
exec "$real_git" "\$@"
EOF
chmod +x "$TMP/fakebin/git"
fresh home6
answers ""
: > "$TMP/git.log"
run --no-deps >/dev/null
[[ "$(cat "$TMP/git.log")" == "clone -q "* ]] && ok "output to a pipe: a quiet download" || bad "pipe: $(cat "$TMP/git.log")"
fresh home7
: > "$TMP/git.log"
out="$(script -qec "bash '$TMP/get/install.sh' --no-deps" /dev/null < /dev/null)"
[[ "$(cat "$TMP/git.log")" == "clone --progress "* && "$out" == *"Cloning into"* && "$out" == *downloaded* ]] \
    && ok "on a terminal: git says how far it is" || bad "terminal: $(cat "$TMP/git.log") $out"
rm -f "$TMP/fakebin/git"

# ── every question about rigs says how to finish ────────────────────────────
fresh home8
answers "$TMP/solo" "$TMP/rigs" ""
out="$(run --no-deps)"
[[ "$(grep -o "Folder (Enter to finish):" <<< "$out" | wc -l)" == 3 ]] \
    && ok "each question says that Enter finishes" || bad "prompt: $out"

# ── logging out at the end of a first install ───────────────────────────────
cat > "$TMP/fakebin/hyprctl" <<EOF
#!/usr/bin/env bash
echo "hyprctl \$*" >> "$TMP/exit.log"
if [[ "\$1" == version ]]; then [[ -n "\${FAKE_STAYS:-}" ]]; exit; fi
[[ "\$1" == dispatch ]] || exit 0
[[ -n "\${FAKE_OLD_CONFIG:-}" && "\$2" == hl.* ]] && echo "Invalid dispatcher" || echo ok
EOF
cat > "$TMP/fakebin/uwsm" <<EOF
#!/usr/bin/env bash
case "\$1" in
    check) [[ -n "\${FAKE_UWSM:-}" ]] ;;
    *)     echo "uwsm \$*" >> "$TMP/exit.log" ;;
esac
EOF
chmod +x "$TMP/fakebin/"*;
export RIGGER_LOGOUT_WAIT=0
exits() { grep -E "dispatch|uwsm|hyprshutdown" "$TMP/exit.log" 2>/dev/null; }
# <home> <answer to the question>: a first install inside a session.
first() {
    fresh "$1"; : > "$TMP/exit.log"
    answers "$TMP/solo" "" "$2"
    out="$(HYPRLAND_INSTANCE_SIGNATURE=test run --no-deps "${@:3}")"; code=$?
}
first out1 y
[[ "$out" == *"every window closes"*"Log out now? [y/N]"* ]] && ok "a first install asks, and says that every window closes" || bad "question: $out"
[[ $code == 0 && "$(exits)" == "hyprctl dispatch hl.dsp.exit()" ]] && ok "yes: Hyprland is told to exit" || bad "yes: $code $(exits)"
[[ "$out" != *"still logged in"* ]] && ok "and nothing more is said when it does" || bad "gone: $out"
FAKE_STAYS=1 first out1b y
[[ $code == 0 && "$out" == *"still logged in"*"log out yourself"* ]] && ok "Hyprland says ok and stays: you are told to log out yourself" || bad "stays: $code $out"
FAKE_OLD_CONFIG=1 first out2 y
[[ "$(exits)" == *$'\n'"hyprctl dispatch exit" ]] && ok "a session on the old config format gets the old word" || bad "old config: $(exits)"
FAKE_UWSM=1 first out3 y
[[ "$(exits)" == "uwsm stop" ]] && ok "under uwsm: uwsm stop, and nothing else" || bad "uwsm: $(exits)"
first out4 ""
[[ $code == 0 && "$out" == *"Log out now?"* && -z "$(exits)" ]] && ok "Enter means no" || bad "enter: $code $(exits) $out"
out="$(HYPRLAND_INSTANCE_SIGNATURE=test run --no-deps)"
[[ "$out" != *"Log out now?"* && -z "$(exits)" ]] && ok "an update doesn't ask" || bad "update: $out"
first out5 "" --yes
[[ "$out" != *"Log out now?"* && -z "$(exits)" ]] && ok "--yes is not a yes to closing every window" || bad "--yes: $(exits) $out"
fresh out6; : > "$TMP/exit.log"
mkdir -p "$XDG_CONFIG_HOME/rigger"; echo "solo = $TMP/solo" > "$XDG_CONFIG_HOME/rigger/rigs.conf"
out="$(HYPRLAND_INSTANCE_SIGNATURE=test RIGGER_TTY=/nonexistent run --no-deps)"
[[ "$out" == *"Done."* && "$out" != *"Log out now?"* && -z "$(exits)" ]] && ok "no terminal: no question" || bad "no tty: $(exits) $out"
fresh out7; : > "$TMP/exit.log"; answers "$TMP/solo" "" y
out="$(run --no-deps)"
[[ "$out" != *"Log out now?"* && -z "$(exits)" ]] && ok "outside Hyprland: no question" || bad "no session: $(exits) $out"

# ── nothing outside the sandbox ─────────────────────────────────────────────
[[ ! -e "$REPO/.config/rigger" ]] && ok "nothing was written into the repo" || bad "repo touched"

exit $failed
