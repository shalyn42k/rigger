# Rigger — rules for working in this repo

Rigger switches a whole Hyprland desktop (a "rig": someone's dotfiles) with one
keypress and shows every rig's keybinds in one window. What it does for users
is in `README.md`; this file is what the code doesn't tell you.

These rules win over the owner's global ones where they differ.

## How to work here

- **English in the repo, Russian in chat.** Docs, comments, CLI and UI strings,
  test output, commit messages: plain human English, not telegraphic. Talk to
  the owner in Russian.
- **Commits under the owner's name only.** Conventional Commits, no
  `Co-Authored-By`, no "Generated with" line, in commits, tags, releases, PRs.
  The subject says what is true now, in the style of `git log`
  ("fix(rigs): a wordmark is not a logo").
- **Commit locally, don't push.** A local commit on `develop` needs no
  question once every command in "Check" is green; say what was committed and
  which checks passed. Nothing goes to GitHub, and nothing is tagged, until the
  owner has tried the change by hand and said so in this session: any push,
  moving `main`, tags, releases, anything that rewrites history. A "yes"
  passed on by another session doesn't count. Hand over what to check and how
  (`docs/manual-testing.md` is the checklist for a release).
- **Work on `develop`.** `main` only receives what is ready: fast-forward
  `develop` into `main` when the owner says it is ready. Never commit to `main`.

## Two remotes

- `origin` is the private `rigger-dev`: every branch lives there.
- `public` is the public `rigger`: it gets `main` and release tags, nothing
  else. `.githooks/pre-push` refuses anything else; on a new clone run
  `git config core.hooksPath .githooks` (see `.githooks/README.md`).
- So anything committed reaches the public repo once `main` moves. `docs/` is
  ignored on purpose: design notes, specs and checklists stay on the owner's
  machine, users get the README. Don't `git add -f` them. The one exception
  is `docs/architecture.md`, which is tracked.

## Versions and releases

- Versions stay `0.x` until 1.0.0. 1.0.0 means: no known bugs, installable from
  the AUR, works with any lua Hyprland dotfiles, tested by the owner on several
  of them. Don't call anything 1.0 or "ready" before that.
- Every major update gets an annotated tag `vX.Y.Z` on `main`: subject
  "rigger X.Y.Z", one summary line, what changed in plain words, a "Fixed:"
  paragraph. Check each claim against the commit bodies before tagging: a wrong
  line once had to be fixed with a force-pushed tag.
- Bump `pkgver` in `packaging/aur/PKGBUILD` with the tag.
- A big update also gets a GitHub release whose title and body are the tag's,
  word for word (`gh release create --notes-file`).

## Rules of the code

- **A rig is never modified.** Rigger reads a rig's folder and keeps everything
  of its own in `~/.config/rigger`. Lookups go to rigger's side first, then into
  the rig (`rig_file` in `bin/rigger`), so a rig the user doesn't own still works.
- **Reading a rig runs it.** A rig's `hyprland.lua` is executed with the real
  `os` and `io`; only Hyprland's calls are stubbed (`lib/hl_stub.lua`). Treat
  anything that comes out of a rig (names, paths, commands) as untrusted: quote
  it before it reaches a shell or Lua. Names like `.` and `..` are refused.
- **No paths from one machine.** Nothing may assume the owner's home, monitors
  or rigs; `tests/` checks for home paths. The repo root is found by walking up
  to `rigs.conf.example`, not by `..`.
- **`rigger install` installs nothing.** It checks for its tools and stops. One
  check is a fixed path, `/usr/bin/qs`, so a fake on `PATH` doesn't satisfy it.
- **A skipped check is not a pass.** `tests/qml_lint.sh` exits 0 with a "skip"
  line when `qmllint` is missing, and `tests/qml_load.sh` when `qs` is. Read the
  output, not only the exit code. Lint passed a QML file with no imports once;
  only loading it showed the switcher was dead.

## Architecture and the red zone

`docs/architecture.md` has the layers, what a switch does step by step, the
decisions behind them, the **red zone** (files where a mistake costs the user
their desktop or login) and the list to go through before calling work done.
Read it before changing anything under `.config/hypr-shared/`, `lib/links.sh`
or the switch, install and uninstall code in `bin/rigger`.

## Check

Run all of these before saying "done" and before a commit:

```bash
for t in tests/*_test.sh; do bash "$t" || echo "FAILED: $t"; done
bash tests/qml_lint.sh          # needs qmllint and quickshell; a "skip" line means it did not run
bash tests/qml_load.sh          # loads the switcher's QML for real, offscreen; needs qs; a "skip" line means it did not run
git ls-files -z | xargs -0 file | grep -E "(shell|bash) script" | cut -d: -f1 | xargs shellcheck -S error
```

CI (`.github/workflows/ci.yml`) runs the first and the third in a clean Arch
container as an ordinary user, with empty stand-ins for `hyprctl`,
`notify-send` and `/usr/bin/qs`. It does not run the QML lint or the QML load and cannot test a
real session: that part is `docs/manual-testing.md`, by hand.
`shellcheck` still reports about twenty warnings; only errors fail the check.

## Where things are

- `bin/rigger` — the command; `bin/kbm`, `bin/rig-update` — keybind map, updater.
- `lib/*.sh`, `lib/*.lua` — registry, links, daemons, rig loading and bind reading.
- `.config/hypr-shared/` — what Hyprland loads: the entry point and the contract binds.
- `src/switch/` — the switcher overlay (QML, quickshell); `src/switch/transitions/` —
  one file per look of a switch, chosen by `rigger transition`; `src/settings/` — the settings window (Python, GTK).
- `install.sh` — install and update by one command; `packaging/aur/` — the PKGBUILD.
- `tests/` — sandboxed shell tests with fake `pacman` and `sudo`; `tests/settings/` — Python unit tests.

@docs/architecture.md
