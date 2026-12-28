# Architecture

How rigger is put together, for whoever changes it next. What it does for a
user is in `README.md` and the other pages of `docs/`. Every claim here was
checked against the code.

The code carries no comments. Why something is done the way it is stands here,
or in the commit that did it.

Checked against the code at 0.7.4.

## Three layers

| Layer | Files | What it does |
| :--- | :--- | :--- |
| The command | `bin/rigger`, `lib/*.sh` | Registry, symlinks, state, daemons, install and uninstall |
| Lua inside Hyprland | `.config/hypr-shared/*.lua` | The config Hyprland actually loads: it loads the active rig, then rigger's own binds |
| Lua outside Hyprland | `lib/*.lua`, `bin/kbm`, `bin/rigbinds-dump` | Reads any rig's binds without a session, under a fake `hl` |

The two windows sit on top and hold no logic of their own. The switcher
(`src/switch/`, QML on quickshell) and the settings window (`src/settings/`,
Python and GTK) start `bin/*` commands and read their output: lines of text,
TSV or JSON. They never read `rigs.conf` themselves. What the registry commands say to a person is
in `lib/answers.sh`, on stderr; a bare rig name on stdout, only when that is not a
terminal, is for programs.

The switcher knows no rig by name. `rigger scan` gives it each rig's wallpaper,
the colour file its `palette` names and its layout word; `src/shared/palette.js`
holds the pure part (which keys a JSON has, the accent of a picture, the derived
tokens). `Quantizer.qml` is loaded by name, so that a quickshell without
`ColorQuantizer` loses only the colours taken from wallpapers. The colours
of the active rig come before its panel is drawn, and stay until it closes. An
accent taken from a wallpaper is kept in `accents.json` in the state folder, with
the path, inode, time and size of the picture (`rigger scan`, last column), and is
there with the list of rigs. A picture not seen before is read first, 45-95 ms; past
200 ms the panel opens grey and stays so (3 s if `rigger scan` never answers). Every opening reads all rigs, so a switch
finds the target's accent there.

`contract.lua` and `remap.lua` are shared: the compositor and the command-line
tools load the same file, so a bind is parsed one way everywhere.

## What rigger owns on disk

- `~/.config/hypr` — rigger's. `hyprland.lua` there is a symlink to
  `entry.lua`; the other entries are symlinks into the active rig. Whatever was
  there before install is kept as `*.pre-rig` and comes back on uninstall (a
  link that was there is written down in the state folder instead; rigger's
  folder is built as `.hypr-rigger-new` before the link is removed, so a
  missing `hypr` with that beside it is a run cut off, and the record stays).
  Uninstall works through `~/.config/.hypr-rigger-*`, its own temporary names, and moves
  files it didn't make to `~/.config/hypr.leftover`.
- `~/.config/<dir>` for each folder the active rig ships — symlinks, listed in
  a manifest so the next switch removes exactly what the last one made. A link
  is rigger's only while it says what rigger wrote there (see `links.to`
  below). Any other link is the user's: a switch keeps it as `*.pre-rig`, like
  a folder, and uninstall leaves it. One that already points where the rig's
  would is left in place and not listed.
- `~/.config/hypr-shared` — a symlink to this repo's `.config/hypr-shared`,
  whose `bin` is itself a symlink to `bin/`. Binds, the entry point and the QML
  all call `~/.config/hypr-shared/bin/rigger`. Break either link and nothing
  can find the command. A package must copy the `bin` link as a link.
  Uninstall takes it last, and only when it leads into this repository or
  nowhere; a `hypr-shared.pre-rig` then comes back.
- `~/.config/rigger/` — `rigs.conf`, `contract.conf`, and per rig
  `rigs/<name>/` (excluded folders, changed binds, chosen logo and wallpaper,
  a `palette` file).
- `$XDG_STATE_HOME/rigger/` — `active` (the source of truth for the active
  rig), `links` (the manifest), `links.to` (where each listed link was
  pointed), `autostart` and `env` (what the rig asked to start), `last-error` (what went wrong at the last config load; a load that
  goes well removes it), `session` (whose
  `session.sh` is running, and the script that stops it), `last-switch` (where the last switch's time went: one
  line per stage in milliseconds, plus the overlay's own lines; each switch
  starts a new file and the nine before it rotate to `last-switch.1` … `.9`),
  `accents.json` (the colours read from wallpapers, a cache). `contract-applied` lives in a second folder,
  `$XDG_STATE_HOME/rigswitch/`, a name left from before the rename.
- `$XDG_RUNTIME_DIR/rigger/` — the still frame shown during a switch, and the list
  of rigs (`scan-<pid>`) that `rigger menu` makes while quickshell starts. The
  switcher finds it by `RIGGER_SCAN` and runs `rigger scan` itself when it isn't
  there and isn't being written. Both go when the switcher closes.
- `${XDG_DATA_HOME:-~/.local/share}/rigger-rigs/<name>/`, mode 700 — a user's
  own config, adopted by `rigs add ~/.config/hypr` (`lib/adopt.sh`): `hypr/` is
  the copy (or a link, when `~/.config/hypr` was one) and `.origin` holds the
  source path, its fingerprint and the fingerprint right after adopting (the
  word `link` for both when `hypr` is a link).
  Entries are never removed. Not `~/.local/share/rigger`: that is the clone.

### `links.to`, the order of writes, a full disk

`links.to` holds `link<TAB>target` lines, several per link allowed. The
manifest's last line, `# links.to`, says that it has this record; every reader
skips lines starting with `#`. An older rigger takes the line for a path that
isn't there and drops it when it rewrites the manifest, so after a rollback the
record is known to be stale. With the line, a listed link is rigger's when its
text is among the recorded targets. Without it (an older version, a rollback)
every listed path is rigger's, and what its link says goes into the record
before anything moves. Nothing is guessed from the registry.

`links_apply` writes in this order: the record with the old links and the
planned ones, the manifest the same, then the links, then both again with only
what is there now plus what couldn't be taken or given back. A run cut off
anywhere still knows its own links.

`active`, `links`, `links.to`, `hypr-was-symlink`, `autostart` and `env` are
written beside the old file and renamed over it (`state_put` in `lib/links.sh`,
`write_lists` in `entry.lua`), with no fsync. On a full disk:

- a switch or install stops before anything under `~/.config` changes and names
  the state folder (`active.new` is written before the links are touched; only
  the `hypr-shared` link is there already, because install makes it before the
  record);
- if only the last write of the manifest fails, the wider one stays;
- `__rigger.collect` leaves both old lists and records `last-error`. A login
  then starts what the same rig asked for last time. A switch to another rig
  has removed them already, so it finds none: `daemons_sync` stops and starts
  nothing, leaves `session.sh` alone and the daemons stage fails;
- uninstall still takes everything back, and reports the manifest it couldn't
  rewrite.

Known and left: if the user's link had the same text as rigger's, a switch
moved it to `.pre-rig` and uninstall was cut off right after giving it back,
the second run removes it.

A rig's own folder is read and never written. So is the source of an adopted
config: it may be the only copy.

## A switch, step by step

The switcher starts `rigger switch <name>` detached, with its output in a log,
and follows the log. Each step prints `stage <name> ok|fail`; the last line is
always `active: <name>`. The overlay ends its transition on that line and on
nothing else, so it is printed on failure too, naming the rig the session is
still on.

A config load with an error is not a failed stage. `last-error` is removed
before the reload, read after the daemons stage and printed as
`problem: <one line>` before `active:`; the exit code stays 0. The overlay shows
it for 4 s and does not wait for a shell. Without a session nothing is read or
removed.

Before anything, **lock**: `hyprctl locked`, 1 s and up to three tries. A locked
screen refuses the switch (`stage lock fail`), `--force` or not, because the lock
screen is a program of the old rig and Hyprland stays locked when it dies. No
answer from a Hyprland that is there refuses too; a dead session, or one too old
for the question, counts as not locked. It is asked again at the daemons stage,
right before the old programs stop, and before the old `session.sh stop`; locked by
then, the stage fails and `session` still names the old rig, so choosing the new
one again finishes the job. `rigger daemons` asks as well. Login never asks: a rig
that locks at start must still get its shell. Who holds the lock is not looked for.

A rig that failed to load, asks for no program and has no `session.sh` would leave
an empty screen: the programs of the rig before are left running, by `rigger
daemons` too, and `session` again names the old rig. Going back to that one prints
`kept`: its shell never left, so the overlay doesn't wait for a new one. A rig
that failed after asking for something is switched as usual, even if that
something was not its shell.

0. **health** — the rig's `requires` and `check` (`lib/health.sh`). A need
   marked `!` stops the switch here, before anything has changed; the rest are
   printed as `need` lines and the switch goes on. `--force` skips the stage.
   A path under `~/.config` is judged as it will be after the switch
   (`links_after` in `lib/links.sh`, from the same plan and record that
   `links_apply` uses): the rig before may cover a folder that is about to come back.
1. **preflight** — everything the new rig will take in `~/.config` must be
   free, and the rig must not be `~/.config/hypr` itself
   (`rigs_is_riggers_own`, also asked by `rigs add`): its entry point would load
   itself. If not, stop: nothing has changed yet.
2. **links** — write `active.new`, the record and the manifest; remove the
   old rig's symlinks, make the new ones; rename `active.new`; for another rig,
   remove `autostart` and `env`. The only step whose failure aborts the switch.
3. **reload** — `hyprctl reload`. Hyprland runs `entry.lua` again in a fresh
   Lua state, so the old rig's binds are simply gone.
4. **theme** — the rig's `theme/apply`, then running GTK apps and kitty are
   told to re-read their colours.
5. **daemons** — move the person's programs out of the old rig's scopes
   (`lib/programs.sh`), stop what only the old rig started, start what the new one
   needs, leave running what both share. When the rig really changes (told by
   `session`), the notification daemon's user service is stopped between the
   two: D-Bus starts it outside the scopes. Only mako, swaync, dunst and
   `dbus-*org.freedesktop.Notifications*` units; any other owner of the name
   may be the session's own unit and is left alone. A notify-send before the
   new shell is up starts the service again. Players that were Playing before the
   stop and pause during it are sent Play (`lib/players.sh`).
6. **hooks** — the user's `post-switch`.

`install.sh`, updating a clone inside a session, runs one `hyprctl reload` when
`hyprctl configerrors` names `hyprland.lua`: Hyprland may have read `entry.lua`
while git was replacing it, and then it stops watching the file.

The switcher shows the new rig's wallpaper full-screen once `active:` arrives, so
the last frame is the same wallpaper with nothing popping in. It fades out when the
layer set has settled and the new shell has drawn its own wallpaper on every
monitor, or after 8 s. A wallpaper is a new surface (told by address and process:
Hyprland reuses addresses) on the Background layer, or one on Bottom that fills the
monitor and has been there for a second: end-4 draws its wallpaper there, others a
clear window for widgets. No new wallpaper is waited for after `bare` (the rig starts
nothing) or `kept` (its programs never left), the second only if there was a
wallpaper before the switch: a shell that died meanwhile is started again. Between stage reports the sweep keeps
creeping toward the next step and never gets ahead of the switch.

At login the same happens from the other end: `entry.lua` loads the rig, then
`hypr-local/hyprland.lua` (this machine's own settings), then rigger's binds,
and on `hyprland.start` calls `rigger login` for daemons, theme and hook.

## Decisions and why

- **Uninstall exchanges the folder, it doesn't empty it.** The user's config
  and rigger's folder swap places in one step (`mv --exchange`, or two renames
  where that isn't supported), so Hyprland never finds `hyprland.lua` missing.
  Rigger's folder is cleaned after that, away from where Hyprland looks. Only
  symlinks and empty folders are removed, and a run cut off anywhere can be
  repeated.
- **The rig that is already on is refreshed, never stopped.** Its `session.sh`
  is not called: `stop` would kill the shell that the daemons stage has just
  left running, and nothing would start it again. "Already on" is asked of
  `state/session`, not of `active`: `active` is written before the daemons
  start, so after a switch that was cut off it names a rig that never came up,
  and choosing that rig again finishes the job. A program missing from the
  autostart is started; one whose scope still holds a child counts as running.
  The switcher closes at once, with no transition, and a notification says
  whether the refresh worked.
- **One switch at a time.** A second `rigger switch`, or a login, waits for the first
  (`state/switch.lock`), so the one asked for last wins whole. `flock -o` holds
  the lock, not the switch, or a daemon would inherit it. After 20 s it goes
  ahead without the lock.
- **Reload, not unbind.** Removing binds one by one by their handles crashed
  the compositor. A reload rebuilds the whole set from nothing.
- **An action is looked for on rigger's side first.** `rigdo` takes
  `~/.config/rigger/rigs/<rig>/actions/<name>`, then `<rig>/actions/<name>`, file by
  file, so a rig nobody may edit can still get one. A file of the user's that can't be
  run is reported; falling back to the rig's would hide it.
- **Uninstall reads the config it is about to give back.** A rig that loads
  `hypr-shared` can't load without rigger. `links_returning` says which config will be
  back and has the same branches as `links__restore_hypr`: change both. The check reads
  text and guesses, so it only asks; `--force` always goes on.
- **`__rigger` says who is loading the config.** The line uninstall prints to keep
  `hypr-local` working is skipped while that table is there, or each key would be
  bound twice under rigger. `entry.lua` makes it, and `lib/rigload.lua` an empty one,
  so that reading a rig agrees with running it.
- **`rigdo` watches an action for two seconds.** It runs the action as a
  child with its stderr in a pipe to a `gawk` reader that keeps only the last
  line, in a temp folder (under `XDG_RUNTIME_DIR`, or in rigger's state folder
  without it, never `/tmp`): a file would grow in memory for as long as a shell
  lives. An action that fails inside the window
  gets a notification with its last stderr line; one still running after it
  (a launcher, a screenshot) is left alone. `RIGDO_WATCH` changes the window.
  With `exec`, a dead shell meant a key that silently did nothing.
- **A rig's `exec` calls are caught, not run.** `entry.lua` records
  `hl.exec_cmd` and `hl.on` while the config loads. Otherwise every reload
  would start another copy of each daemon. `rigger` starts them once.
- **Daemons are systemd scopes, not pids.** `qs -d` forks away, so a pid says
  nothing. A scope is named after a hash of the command, which is how a daemon
  both rigs use (keyring, polkit) is recognised and left alone.
- **`hl.env` is recorded and exported to the daemons.** Without it a rig's
  shell starts with its variables empty.
- **Every shared module loads inside `pcall`.** A broken `rigbinds.lua` is
  replaced by a stand-in that carries every function its callers use; a broken
  rig still leaves the switcher and settings binds working. The user gets a
  notification, not a session without keys.
- **Rigger's own two keys depend on nothing the user edits.** `contract-binds.lua`
  binds the switcher and the settings first, then the shared keys if
  `contract.conf` can be read, and only then reports the error. A combo with no such
  key costs nothing else: Hyprland skips it and names it in `hyprctl configerrors`. If that file or
  `contract.lua` is broken itself, `entry.lua` binds the two, taking off first what
  a half-done load may have left.
- **The settings window is started, not checked.** What it needs is looked for only
  when it exits with an error: the checks cost three starts of python at every opening.
- **A daemon's stop is bounded.** Each scope is started with
  `TimeoutStopSec=4`, so a daemon that is slow to exit after SIGTERM is killed
  by systemd after 4 s. The old rig is still completely gone before the new one
  starts; a switch just never waits longer than that.
- **The old rig stops all at once, and is asked twice.** One `systemctl stop`
  names every scope the new rig does not want. Those still there after 1 s get
  one more SIGTERM (`systemctl kill`), what a second Ctrl-C means to most
  programs; a night light fading the colour back took 4 s after one and 0.2 s
  after two. The second signal goes only to units from the stop list, so a
  shared daemon never gets it. The bound stays 4 s. No order between the old rig's
  programs is promised.
- **What the person opened stays open** (`lib/programs.sh`). A program started from
  a panel's menu is born in the panel's scope, and stopping the scope ends it; a
  Chromium one moves only its main process out, and crashes when its helpers are
  stopped. So before the old scopes are stopped, every program in them moves into a
  scope of its own (`app-rigger-…`, made with `StartTransientUnit`). It is the
  rig's if it was born within 3 s of its scope, was started by the autostart
  command itself, or draws a panel. It is the person's if it is none of these and
  has a window, a tray icon, a main process that has left, or a child on a
  terminal. Only the scopes the new rig doesn't want are looked at: taking a
  service out of a shared one would make rigger start a second. Units that
  systemd would stop together with them are looked into as well: tmux ties each
  pane's to the one its server was started in.
- **Not known is not empty.** The old scopes are stopped only after a whole round of
  asking Hyprland, the tray and systemd and reading `/proc` ended with no program
  left in them. A silent one of these, or a process that can't be read, is a refusal:
  before the switch if it shows there, else nothing is stopped, the daemons stage
  fails, `session` keeps the old rig, and the `refused:` line (the switcher shows it)
  and a notification say why or name the program. `--close-programs` goes on without asking; not `--force`, which the
  switcher passes by itself.
- **A scope's birth is in its description** (`rigger born=<n>`): hundredths of a second
  since the boot with sleep counted, as `/proc` gives them for a process. systemd's
  own times are the time of day, which a clock set after login moves, and one that
  stops while the machine sleeps.
- Known and left: a program with none of the signs goes down as before, as does one
  opened within those 3 s or with no window yet. A helper the panel starts late
  through a program goes with that program. A panel started by hand in a terminal
  goes with the terminal, and then there are two.
- **Music goes on across a switch.** A rig may bring its own sound engine; when
  it leaves, its output disappears and a browser pauses the page by itself.
  `daemons_sync` notes the MPRIS players that are `Playing` before it stops
  anything, and a background watcher sends one `Play` to each it sees `Paused`,
  until 1 s after the stop (5 s at most). It does not wait for the new rig's
  output: a rig may have no engine at all, and the new shell takes seconds to
  start. A player paused before the switch is never started; a pause by hand in
  that second is undone once. Sound with no MPRIS player is not covered.
  `playerctld` is skipped, as a proxy for the others.
- **Config files are written through a temp file**: write, parse the result,
  rename. A registry edit that would not parse is refused.
- **The running config is copied, not registered.** A rig whose path goes
  through `~/.config/hypr` would name rigger's own folder after install, and
  `entry.lua` would load itself. The copy is built in an `.adopt-*` temporary
  and moved into place whole; the registry line is written last, so an add that
  was cut off is finished by running it again.
- **A config rigger can't find is named, not guessed.** Looking deeper would take lock
  screens and login screens for desktops. `rigs add` lists every `hyprland.lua` with the
  command for it (exit 4), and the choice is in the rig's own line: `path/./folder`. One
  line, so renaming, removing and editing by hand can't part them. An older rigger reads
  it as a plain path to a folder with `hyprland.lua` at its top. When the named folder
  can't be used the rig is a problem, and a `rigs =` line over it doesn't bring it back
  with a guess. `root`, the folder whose subfolders go into `~/.config`, is empty for such
  a rig, unless the named folder is called `hypr`.
- **Two registry parsers.** `lib/rigs.sh` and `lib/rigs.lua` both read
  `rigs.conf` and must agree: the set of folders linked into `~/.config`
  comes from them. Change one, change the other.
- **`kbm apply` sends one line.** A chunk with a newline in it does not reach
  the compositor.

## Reading someone else's rig

`lib/rigload.lua` runs the rig's `hyprland.lua` with `hl` replaced by
`lib/hl_stub.lua`: binds are recorded, `exec` and `on` are recorded and not
run, every other call returns a placeholder. `os` and `io` are the real ones,
so the rig's code really runs. Reads under `~/.config/hypr` are redirected
into the rig being read, so an inactive rig sees its own files; writes are not
redirected. After the rig it runs this machine's `hypr-local/hyprland.lua`,
unredirected, as the entry point does: what it binds is owned by `machine`, no
remap rule reaches it, and a contract the rig loaded is put back on top. An
error there is reported apart from the rig's (`localError` in the dump).

A rig's `palette` file and the JSON it names are read as data: a line with a
control character is dropped, nothing in either is expanded or run, and the
JSON is read with an argument list, at most 256 KiB of it.

`rigger scan` also runs a rig's `theme/wallpaper` if it has one, with no stdin
and 2 s to answer; after that the wallpaper is looked for in the rig's files.

`rigger check` and `doctor` (text only) also read what the rig starts. So does a
switch or `rigger daemons`, for 2 s, when the rig failed to load and hypr-local
starts something (`starts_nothing`); nothing else does. The stub only records `hyprland.start` handlers, so `rigload` runs them,
with everything that starts a program or writes, removes or renames a file doing
nothing (`put_gate`, in place before the config loads), and drops what they bind.
10 s and 2 GiB of address space; past that the text says it could not be read. The
gate is shut for the handlers only: the config itself runs as in any other reading.
It doesn't cover a file the config had opened for writing, or a C module.

So adding a rig runs its code, before any switch. Everything that comes out of
a rig (its name, paths, commands) is untrusted input.

## Red zone

A mistake here costs the user their desktop, their login or their `~/.config`.
Before editing one of these: say what can break and how it will be checked,
then try that part by hand in a real session.

| File | What breaks |
| :--- | :--- |
| `.config/hypr-shared/entry.lua` | An error at the top level: no binds, no switcher, no login into a rig |
| `.config/hypr-shared/rigbinds.lua`, `contract-binds.lua`, `contract.lua`, `remap.lua` | Binds lose their owner, the contract binds vanish, or every changed bind is dropped |
| `lib/links.sh` | A wrong release does not give `~/.config/hypr` back; the next login gets Hyprland's defaults |
| `bin/rigger`: `cmd_switch`, `links_and_state`, `cmd_login`, `cmd_install`, `cmd_uninstall` | A desktop assembled from two rigs, or an uninstall that does not restore |
| `lib/rigs.sh`, `lib/rigs.lua` | The wrong folders linked into `~/.config` |
| `lib/daemons.sh` | Shared daemons (keyring, polkit) killed on a switch |
| `lib/programs.sh` | The person's windows closed on a switch, or two panels after it |
| `bin/rigdo` | Every contract keypress |
| `install.sh` | Install and update on someone else's machine |

## What the tests do not cover

The tests are sandboxes around the registry, rig art, rig loading, `doctor`,
the installer, adopting a config, uninstall and the settings models. `entry.lua` has a sandbox test of its
load order and its error records (`tests/entry_test.sh`, under a stub `hl`, not
real Hyprland). `lib/links.sh` and uninstall have sandbox tests
(`tests/links_test.sh`, `tests/uninstall_test.sh`), with no live session; what
`links_after` says is compared with the disk after a real `links_apply`
(`tests/needs_after_test.sh`).
`cmd_switch` and its stages (`tests/switch_test.sh`) and stopping and keeping
daemons (`tests/daemons_stop_test.sh`) run against a fake systemd, so real
signals and real scopes are not covered; players (`tests/players_test.sh`) run
against a fake `busctl`, with no real bus, player or sound. Nothing automated covers the other Lua
that runs inside Hyprland, the QML or the GTK window itself. For those
the only check is a real session, by hand.

`tests/nested.sh` runs real Hyprland, quickshell and the switcher in a sandbox
of its own and switches to the shell in `tests/shell`, which misbehaves on
request; it also checks what a resting and a moved pointer choose, that a locked screen is
not switched, and, frame by frame, that the picker keeps its colours. CI doesn't
run it, having no compositor, and it is not in the list below: run it by hand
after a change to the switcher or to a switch.

## Before calling it done

- All of these are green, and the two QML checks printed no "skip" line, which
  would mean that they did not run:

  ```bash
  for t in tests/*_test.sh; do bash "$t" || echo "FAILED: $t"; done
  bash tests/qml_lint.sh          # needs qmllint and quickshell
  bash tests/qml_load.sh          # needs qs
  git ls-files -z | xargs -0 file | grep -E "(shell|bash) script" | cut -d: -f1 | xargs shellcheck -S error
  ```

- Changed logic has a test, or the handover says plainly that it has none and
  what to try by hand instead.
- A file from the red zone was touched: its risks were written down first, and
  the handover says what to try by hand.
- Nothing from a rig reaches a shell or Lua unquoted. Nothing assumes one
  machine's home, monitors or rigs.
- A new command, option or file under `~/.config/rigger` is in `README.md` or
  in the help text of `bin/rigger` (`usage`).
- `rigs.sh` and `rigs.lua` still agree.
