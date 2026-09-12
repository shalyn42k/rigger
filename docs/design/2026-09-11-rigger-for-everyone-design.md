# Design: rigger for everyone — install, set a path, it works

Date: 2026-09-11
Status: implemented 2026-09-12, except the frozen frame

> **What's in.** The registry and rig discovery, linking with backups and a
> manifest, `entry.lua`, autostart interception with systemd scopes, the switch
> pipeline, and the `rigger` CLI (install, uninstall, switch, menu, settings,
> status, doctor). Covered by `tests/`: registry, links, entry point, daemons,
> switch pipeline.
>
> Verified against the author's real rigs in a nested headless Hyprland: caelestia
> loads with 98 binds and stays at 98 across a reload, serpantinum at 113 — the
> set is rebuilt, not stacked. Both rigs' autostart was collected without being
> started, and the entry point called `rigger login` exactly once.
>
> **What's left.** The frozen frame during a switch (part 2), and everything under
> "Future" below. `dotprofile`, `rigswitch-install`, `rig-new` and `scan-rigs.sh`
> are gone — `rigger` replaced them.

## Problem

Rigger can keep several rigs and switch between them, but it only works for
its author. Someone on Arch who clones the repository runs into this:

| What | Why it doesn't work |
| :--- | :--- |
| Session start | `hyprland-rig.desktop` and `start-hyprland-profile` live in the author's personal dotfiles |
| Switcher bind | `SUPER+SHIFT+D` is bound from the rig's entry point by a prelude — someone else's rig doesn't have it |
| Contract | the 13 combos in `contract.conf` load last and remove the binds of someone else's rig |
| `rigs.conf` | points at `~/dotfiles/profiles`; `dotfiles =` is required, without it `dotprofile` exits |
| Personal code | rig-theme, fastfetch, Discord, Obsidian `Shalyn_Vault`, a fallback to caelestia |
| The rig's shell | without `session.sh` a switch doesn't stop the old shell or start the new one |
| What gets linked | six hard-coded directories; `kitty`, `fish`, `quickshell/…` stay shared |

The goal: **people keep their rigs in folders however they like, write the path
into a config — and everything works.** Nothing inside a rig is moved or added
for rigger's sake.

## Decisions (approved in conversation on 2026-09-11)

| Question | Decision |
| :--- | :--- |
| Where a rig comes from | a folder on disk; no URLs, no import from `~/.config` |
| Rig config format | lua only (`hyprland.lua`); `.conf` is future work |
| What gets linked | rigger finds `hypr/` by itself and takes the folders next to it |
| Registry | both a folder of rigs (`rigs =`) and single `Name = path` lines |
| Name in the switcher | the key left of `=`; for scanned rigs, the folder name |
| Shell and daemons | rigger intercepts the rig's autostart and reconciles it on a switch |
| How Hyprland learns about rigger | rigger owns `~/.config/hypr` with its own `hyprland.lua` |

## Already done

Safe linking (`bin/dotprofile`, `tests/dotprofile_links_test.sh`): a real
directory in `~/.config` is moved to `<dir>.pre-rig`, a rig without that
directory gives the original back, and an occupied backup means refusing without
changes. `dotprofile update` refuses to run over a real directory. The
`claim_link` / `release_link` functions are the basis for part 2 below.

---

## Part 1. How rigger sees rigs

### Config

`$XDG_CONFIG_HOME/rigger/rigs.conf` (by default `~/.config/rigger/rigs.conf`).
The repository ships only `rigs.conf.example`; the project carries no paths of
its own.

```
# A folder of rigs: every subfolder where hypr/hyprland.lua is found is a rig.
rigs = ~/dotfiles/rigs

# A single rig: on the left, the name to show in the switcher.
Caelestia = ~/dotfiles/rigs/caelestia
Work rig  = ~/work/rig
```

Grammar:

- a line is `key = value`; empty lines and lines starting with `#` are ignored;
- the `rigs` key is reserved and may repeat; anything else on the left is a rig
  name (outer spaces are trimmed; spaces inside and non-Latin letters are
  allowed);
- the value is a path, a leading `~` is expanded;
- a line without `=` (the old `name path` format) is a parse error; `rigger
  doctor` prints the line and a hint about the new format.

The repository root marker, which scripts look for by walking up the tree,
changes from `rigs.conf` to `rigs.conf.example`.

### Finding a rig inside a folder

For a folder `P`, rigger looks for a `hypr` directory containing `hyprland.lua`
at most three levels below `P`:

```
P/hypr/hyprland.lua                  depth 1
P/.config/hypr/hyprland.lua          depth 2
P/dots/.config/hypr/hyprland.lua     depth 3
```

- the walk skips hidden directories other than `.config`, and `node_modules`;
- the shallowest match wins;
- two or more at the same (shallowest) depth make the rig invalid, and `doctor`
  prints both paths;
- symlinks to directories are followed.

The `hypr` directory found is **H**, its parent is **R** (the rig's config root).

### Registry

Parsing goes top to bottom:

- `rigs = D` — every direct subfolder of `D` where an `H` is found becomes a rig
  named after the subfolder. A subfolder without `H` isn't a rig and isn't an
  error;
- `Name = P` — a rig with that name. `P` without `H` is a `doctor` error.

If the same folder (by `realpath`) is both found by a scan and written as a
line, the name from the line wins regardless of order in the file. Two
different rigs with the same name are a `doctor` warning; the first one in file
order wins.

The scan runs on every registry access (opening the switcher, a switch,
`doctor`): it's a walk three levels deep and takes a fraction of a second. There's
no cache, so a new rig shows up immediately.

There are still two registry implementations — `lib/rigs.sh` and `lib/rigs.lua`
— and `tests/rigs_parity_test.sh` still checks they agree. For every rig both
return `name`, `path` (P), `hypr` (H), `root` (R).

### What gets linked into `~/.config`

A rig's set is the direct **subdirectories** of `R`, except:

- `hypr` (linked in a special way, part 2);
- hidden ones (`.git`, …);
- rigger's service names: `actions`, `patches`, `theme`;
- the ones listed in `~/.config/rigger/rigs/<Name>/exclude` (one name per line).

Files in `R` aren't linked.

### Rigger keeps its own data about a rig

`~/.config/rigger/rigs/<Name>/` — `actions/`, `session.sh`, `logo.svg`, `role`,
`twins`, `*-runtime.lua`, `exclude`. Each file is looked up there first, then in
`P`. That way rigs that already carry all of this inside (both of the author's
rigs) keep working without changes.

Renaming a rig by hand in `rigs.conf` doesn't move
`~/.config/rigger/rigs/<old>/`; `doctor` reports a directory that has no rig.

### The active rig

`$XDG_STATE_HOME/rigger/active` — three lines: the name, `P`, `H`. `rigdo` (on
every key press) and the entry point read only this file — no scan.

---

## Part 2. Session start and switching

### `~/.config/hypr` belongs to rigger

`~/.config/hypr` is a real directory:

```
~/.config/hypr/
  hyprland.lua   -> ~/.config/hypr-shared/entry.lua
  <every entry of H except hyprland.lua> -> H/<entry>
```

Rig paths like `~/.config/hypr/...` keep leading into the rig. A file the rig
creates at runtime right in the root of `~/.config/hypr` ends up in rigger's
directory; `doctor` shows such files. Writes into subdirectories go through the
symlinks into the rig.

### The `entry.lua` entry point

Hyprland runs `entry.lua` at login and on every `hyprctl reload`:

1. **Bind registry** — `dofile(rigbinds.lua)`. The prelude becomes reentrant:
   the original `hl.bind` / `hl.unbind` are captured once (running it again
   doesn't wrap the wrapper), and the ownership registry is reset on every run —
   after a reload the old binds and their handles are gone. The prelude lines in
   the author's rig entry points are harmless.
2. **Autostart interception** — `hl.on` is wrapped: subscriptions to
   `hyprland.start` are collected into `__rigger.autostart` (reset on every run)
   and not passed to Hyprland; other events pass through untouched. Rigger
   itself keeps exactly one live subscription to `hyprland.start`.
3. **Module cache reset** — `__rig.reset_modules()`: after a switch `require`
   won't hand back the previous rig's modules. Closes `docs/tech-debt.md` #2.
4. **The rig** — `active` is read; `__rig.begin(<name>)`;
   `pcall(dofile, H .. "/hyprland.lua")` by its real path (the rig locating
   itself via `debug.getinfo` sees its own directory). On error: a
   `notify-send` notification with the text and a record in
   `$XDG_STATE_HOME/rigger/last-error`. If there's no `active` file, the step is
   skipped with a "no active rig selected" notification.
5. **Rigger's binds** — `contract-binds.lua`: the switcher, the reference, then
   the contract. Always runs, including after a failed step 4: there's a way
   back from any state.

Rigger's `hyprland.start` subscription runs the autostart collection (below) and
calls `rigger login`: daemon reconciliation, the active rig's
`session.sh start`, the hook.

### Switching: `rigger switch <Name>`

Every stage prints `stage <name> ok|fail` — the protocol with the switcher
overlay.

| # | Stage | What it does | On failure |
| :--- | :--- | :--- | :--- |
| 1 | `preflight` | every place the new rig will occupy (in `~/.config/hypr` and `~/.config`) is free, already our symlink, or a real path with a free `.pre-rig` | exit before any change |
| 2 | `links` | remove the previous set's symlinks by the manifest, create the new ones (`claim_link` / `release_link`), write the manifest and `active`; re-apply the GTK theme to running apps if the rig has `gtk-3.0/settings.ini` | exit, no further stages |
| 3 | `settings`, `animations`, `rules` | `dofile` the matching `*-runtime.lua` if present | stage `fail`, the switch goes on |
| 4 | `reload` | `hyprctl reload` — Hyprland runs `entry.lua` with the new rig | stage `fail`, the switch goes on |
| 5 | `daemons` | autostart reconciliation (below), then the old rig's `session.sh stop` and the new one's `start`, if present | stage `fail`, the switch goes on |
| 6 | `hooks` | `~/.config/rigger/hooks/post-switch <name> <P>`, if executable | stage `fail` |

The manifest is `$XDG_STATE_HOME/rigger/links`: the list of paths rigger
created. The previous set is removed by it even if the rig has already been
dropped from the registry, and `uninstall` works from it.

### Frozen frame

The idea comes from [hypr-shell-switcher](https://github.com/kellyson71/hypr-shell-switcher):
while the new shell comes up, you see a still screenshot of the screen instead
of a bar going out, an empty desktop and the new shell appearing piece by piece.

- The switcher overlay starts `rigger switch` itself. **Before starting it**, it
  captures every monitor (`grim -o <output>` into
  `$XDG_RUNTIME_DIR/rigger/freeze-<output>.png`) and shows the capture full
  screen, under the stage animation. The overlay gets one window per monitor
  (today it has one).
- The frame stays until the `daemons` stage ends, then until the new shell's
  layers appear: the set of layer surfaces in `hyprctl layers -j` (other than
  `rigswitch`) stops changing for 500 ms, but no longer than 5 s after
  `daemons`. Then the frame fades out.
- Escape drops the frame right away. If `preflight` or `links` fails, the frame
  is dropped and the overlay shows the error.
- Without `grim` the switch works as it does today, with no frame.
- The overlay isn't affected by daemon reconciliation: a bind starts it, not the
  rig's autostart, so it isn't in `rigger-*.scope`.

Removed from `dotprofile`: the disabled `binds` stage (reload changes binds —
closes `docs/tech-debt.md` #1 if the probe confirms it), the whole `colors`
stage (the author's personal bits move into his hook), the cross-engine relogin
(`rig_engine`, `hypr_provider`, `trigger_relogin`, `write_last_lua`), and the
`state` stage. `dotprofile update` is removed: it's built on the `active` symlink
and the fixed directory list, and neither exists anymore.

### Autostart reconciliation

The split: lua collects, bash acts.

1. **Collect** (lua, inside the compositor). `__rigger.collect()` runs the
   functions in `__rigger.autostart` with `hl.exec_cmd` swapped for a collector:
   commands aren't started but written to `$XDG_STATE_HOME/rigger/autostart`
   (a NUL-separated list). Other calls inside those functions run as usual. On a
   switch the collection is triggered with `hyprctl eval` after the reload; at
   login it runs from the `hyprland.start` subscription.
2. **Reconcile** (bash, `rigger daemons`). Every command lives in its own
   `systemd-run --user --scope --collect --unit=rigger-<first 12 hex of the command's sha1> -- sh -c '<command>'`.
   - `running` — the active `rigger-*.scope` units;
   - `wanted` — the hashes of the commands in the collected file;
   - `running \ wanted` — `systemctl --user stop`;
   - commands whose hash isn't in `running` — started in file order.

What follows: a command both rigs share isn't restarted (keyring and polkit
live through a switch); one-shot commands (`hyprctl setcursor`, `gsettings`)
have already finished by reconciliation time and their scope is gone — so they
run again by themselves; a daemonized process (`qs -d`) stays in its cgroup and
is stopped together with its scope.

Environment: `systemd-run --scope` inherits the caller's environment. Without
`WAYLAND_DISPLAY` and `HYPRLAND_INSTANCE_SIGNATURE` reconciliation starts
nothing, and the stage fails with an explanation.

Not managed: a rig's autostart outside `hl.on("hyprland.start")` — systemd
units, uwsm, starts from other events. `doctor` doesn't know about those; the
limitation is described in the README.

---

## Part 3. Install, defaults, migration, verification

### The `rigger` command

`bin/rigger` — the single entry point for people:

```
rigger install              install / finish installing
rigger uninstall            remove everything installed, restore .pre-rig
rigger switch <Name>        switch rigs
rigger menu                 switcher overlay (SUPER+SHIFT+D)
rigger settings             keybinds reference (SUPER+SHIFT+B)
rigger status               active rig and installed links
rigger doctor               what rigger saw in each rig and what's wrong
```

Internal subcommands (`login`, `daemons`, `scan`) are for the entry point and the
overlay. `dotprofile`, `kbm` and `rigdo` stay as internals; the
`~/.config/hypr-shared/bin/rigdo` path doesn't change — rig binds call it.
`rigswitch-install` is replaced by `rigger install`. `rig-new` is removed: any
folder with `hypr/hyprland.lua` is now a rig. `rig-update` stays and moves to the
new registry API.

### `rigger install`

No `sudo`. Idempotent.

1. **Dependencies.** Required: `Hyprland` with the lua config, `hyprctl`,
   `/usr/bin/qs`, `lua`, `systemd-run`, `systemctl`, `notify-send`, `sha1sum`.
   Optional: `fuzzel` (fallback switcher), `grim` (frozen frame during a
   switch). Prints what's missing; installs nothing itself.
2. **Config.** If there's no `~/.config/rigger/rigs.conf`, it's created from the
   example and the install stops: "list your rigs and run again".
3. **Rigs.** If the registry is empty, stop with the same message.
   `~/.config/hypr` isn't touched before this point: otherwise installing from a
   live session would leave an empty desktop after a reload.
4. **Install.** `~/.config/hypr-shared` -> the repository (as now); the old
   `~/.config/quickshell/rigswitch` and `rigkbm` are removed if they're our
   symlinks; `~/.config/hypr`, if it's real and not ours, moves to `hypr.pre-rig`;
   rigger's directory with `entry.lua` is created; the active rig is the one in
   `active` if it's still in the registry, otherwise the first; the `links` stage
   runs.
5. **Result.** Prints "log out and back in". No reload: daemons started by the
   previous config don't belong to rigger's scopes, and reconciliation would
   start duplicates.

The overlays run as `qs -p <repository>/src/switch` and `.../src/kbm`;
`~/.config/quickshell` is left entirely to the rigs. The overlay gets the rig
scan from `rigger scan` (the same TSV format as today's `scan-rigs.sh`).

### `rigger uninstall`

Removes everything in the manifest and restores `.pre-rig`; deletes `entry.lua`,
the symlinks in `~/.config/hypr` and the directory itself if it's empty,
restoring `hypr.pre-rig`; removes `~/.config/hypr-shared`. It doesn't stop
processes in `rigger-*.scope` — the session isn't torn down. It leaves
`~/.config/rigger` and the state alone.

### Defaults

- `contract.conf` in the repository is empty (only format comments). Lookup:
  `~/.config/rigger/contract.conf`, then the repository. `kbm set` writes to the
  user's file, creating it on first write.
- The list of contract actions is no longer hard-coded: `lib/rigbinds_dump.lua`
  and `tests/rig_actions_test.sh` read it through `contract.read`.
- The switcher and reference binds stay hard-coded (`SUPER+SHIFT+D`,
  `SUPER+SHIFT+B`).

### The author's migration

- `rigs.conf` -> `~/.config/rigger/rigs.conf` in the new format (the rigs stay in
  `~/dotfiles/profiles`); the 13 actions -> `~/.config/rigger/contract.conf`.
- The personal bits of `apply_rig_colors` (rig-theme, borders, fastfetch,
  Discord, Obsidian) -> `~/.config/rigger/hooks/post-switch` in the author's
  dotfiles.
- `hyprland-rig.desktop` and `start-hyprland-profile` are no longer needed —
  login goes through the normal Hyprland session; they're removed in the
  dotfiles (rigger doesn't touch `/usr/share`).
- Both rigs' `session.sh` starts the same things as their autostart
  (`serpantinumd start`, `qs -c caelestia`) — with interception that's a
  duplicate; `session.sh` shrinks to what the autostart doesn't do (seeding
  colors, `kbd-theme-sync`).
- The prelude lines in the rigs' entry points can stay.

### Verification

**0. Probe — done 2026-09-12.** Run in a separate headless Hyprland instance
(`AQ_FORCE_BACKEND=headless`, started with `-c` on a throwaway config), not in
the working session — the lesson of `docs/tech-debt.md` #1. The code was
throwaway and isn't committed. Measured on Hyprland 0.56.2:

| # | What was checked | Result |
| :--- | :--- | :--- |
| 1 | the lua state across `hyprctl reload` | **recreated from scratch.** Globals and `package.loaded` don't survive; the config's run counter went back to 1 |
| 2 | binds across a reload | **rebuilt, they don't stack**: 3 binds before, 3 after |
| 3 | `hl.on` subscriptions across a reload | **don't accumulate** — a handler registered by the previous load is gone with its state |
| 4 | `systemd-run --user --scope` from `hl.exec_cmd` | the process sees `WAYLAND_DISPLAY` and `HYPRLAND_INSTANCE_SIGNATURE`; a child detached with `setsid` stays in the scope's cgroup, and `systemctl --user stop` kills both |
| 5 | the forms of autostart in `hl` | `hl.on`, plus `exec_cmd`, `dispatch` and `timer`, which a rig can call at the top level of its config |
| 6 | a top-level `hl.exec_cmd` across a reload | **runs again every time**: 1 run after the load, 2 after one reload |

What this changes in the design:

- **The entry point needs no re-entrancy tricks.** Every load gets a fresh lua
  state, so the prelude can't wrap its own wrapper and the registry starts
  empty by itself. `__rig.reset_modules()` stays only for the `hyprctl eval`
  path, which shares the state with the config.
- **Closes `docs/tech-debt.md` #2** (the `require` cache): after a reload there's
  no cache to survive.
- **Closes #1** (binds don't follow the rig): a reload rebuilds the bind set
  from scratch, with no stacking and no teardown through handles — so the
  disabled `binds` stage isn't needed at all.
- **Interception has to cover top-level `hl.exec_cmd` too** (item 6), not just
  `hl.on("hyprland.start")`. Otherwise every switch would start a duplicate of
  every daemon a rig launches at config load.

**1. Bash, sandboxed `HOME`** (like `tests/dotprofile_links_test.sh`): config
parsing and scanning (depth, ambiguity, line name priority, duplicates); the
linked set and `exclude`; `preflight` changes nothing on refusal; the manifest
and removing the previous set; `install` stops with no config and with no rigs,
without touching `~/.config/hypr`; `uninstall` restores `.pre-rig`; daemon
reconciliation with `systemctl` / `systemd-run` stubbed on PATH (stop the
difference, start what's missing, leave shared ones alone).

**2. Lua under `hl_stub`:** the order in `entry.lua`; running again doesn't wrap
`hl.bind` twice and resets the registry; `hyprland.start` is intercepted and
other events pass; a failed rig still leaves the switcher bind; autostart
collection writes commands and doesn't start them.

**3. Existing tests** that read real rigs through the registry are skipped when
no rigs are listed. `rig_entrypoint_test.lua` (prelude required) and
`rig_new_test.sh` are removed together with the requirement and the command.

### Order of implementation

0. Probe.
1. Registry: format, scan, bash/lua parity.
2. Linking: the set from `R`, `exclude`, manifest, `preflight`.
3. `entry.lua`: reentrant prelude, interception, module reset.
4. Daemon reconciliation, `rigger login`.
5. The `switch` pipeline, cleaning up `dotprofile`, overlay stages, frozen frame.
6. The `rigger` CLI, `install`, `uninstall`, launching overlays via `qs -p`.
7. Contract defaults.
8. The author's migration, README, `docs/tech-debt.md`.

## Risks

- **Hyprland's lua API is young.** The behavior of reload, `hl.on` and
  `hyprctl eval` may change in the next version; the probe pins down 0.56.2's
  behavior, and tests under `hl_stub` won't notice a change.
- **The variety of other people's rigs.** Autostart outside `hl.on`, files in
  the root of `~/.config/hypr`, hard-coded paths to directories outside `R`,
  shells installed as system packages — each brings its own tail. `doctor`
  covers what can be seen from outside.
- **One-shot commands re-run on every switch** — if a rig puts something
  non-idempotent in its autostart, it will run again.

## Future (not doing now)

- Rigs on `hyprland.conf` (hyprlang): a separate `.conf` entry with `source` and
  the switcher bind; switching between formats means a relogin.
- A rig from a git URL.
- An AUR package.
- Configurable switcher and reference binds (with a hard-coded fallback).
- A rigger settings menu.
- Remapping a rig's native binds in the `hl.bind` wrapper, without editing the
  rig's files.
- Renaming internals (`dotprofile`, `kbm`, `hypr-shared`) to `rigger`.
