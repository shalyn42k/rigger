# Technical debt

A living list of what's known to be off and what can be done about it. Not a
work plan — more like "before touching this piece, read why it is the way it
is".

Started 2026-07-14 after an audit of both rigs' configs.

> **Update 2026-09-06. The switcher is split from the personal dotfiles.**
> Before the split this document described a single repository that held both
> the switcher and the rigs themselves. Now the rigs live in someone else's
> repository, and only `rigs.conf` knows where. So paths like
> `profiles/<rig>/…` no longer exist inside rigger: below, such a directory is
> written as `<rig>/` and resolved through the registry.
>
> The split closed some debt retroactively: the items about manual config
> ports, `bootstrap.sh`, SDDM entries and `start-hyprland-profile` described code
> that moved to the personal repo along with the rigs. They're summarised in the
> "History" section below without details — there's no point searching this
> repository for the files mentioned there.

**Open right now: #3, #12.** #1 and #2 were closed on 2026-09-12 — see the note under
each. Everything else is history.

The numbering changed during this reshuffle. The specs in `docs/` are dated and
refer to the old numbers — here's the mapping so they don't have to be
rewritten:

| Was | Now |
| :--- | :--- |
| #1 two sources of truth | #4 |
| #2 hot switch, #3 broken reload | #5 |
| #4 dead code, #6 small stuff | #11 |
| #5 asymmetries | #6 |
| #7 end-4 | #7 |
| #8 binds don't follow the rig | **#1** |
| #9 `CONTESTED` | #8 |
| #10 SDDM entries | #9 |
| #11 patch in the submodule | #10 |

---

## 1. Binds don't switch on a hot switch (CLOSED 2026-09-12)

> **Closed by making the switch a config re-read.** A probe in a separate headless
> Hyprland (0.56.2) measured what a reload actually does: the config runs again in
> a FRESH lua state, and the bind set is rebuilt from scratch — 3 binds before, 3
> after; 15 before, 15 after on the author's caelestia. Nothing stacks, and no set
> has to be torn down through handles, which is what crashed the compositor.
>
> So there is no `binds` stage anymore. `rigger switch` moves the symlinks and
> calls `hyprctl reload`; Hyprland re-reads rigger's entry point, which loads the
> now-active rig. The registry below still earns its place — it's what tells a
> rig's binds from the contract's in the reference — but the teardown it was
> written for is gone.
>
> The text below is kept as the record of why the handle-based path was abandoned.

Found 2026-09-02 while checking "what actually changes on a switch".

`cmd_switch` applies the stages `links`, `colors`, `settings`, `animations`,
`rules`, `reload`, `daemons`, `state`. **Binds aren't among them.** On a switch
without a relogin, colors, WM settings, animations and window rules become the
target rig's, but the keys stay the same — more precisely, the combos carry the
sets of **both** rigs at once (measured 2026-09-04: 113 binds instead of 99).

Contract combos survive this: they go through `rigdo`, which reads the `active`
symlink at the moment of the key press. The rig-native ones break.

The ownership registry is written and works at config load
(`.config/hypr-shared/rigbinds.lua`, tests in `tests/`), and the contract is
gathered in `.config/hypr-shared/contract-binds.lua` under the `shared` owner.
But the `binds` stage in `cmd_switch` is **commented out**
([bin/dotprofile](../bin/dotprofile), `cmd_switch`): tearing a set down through
handles crashes the compositor.

Two SIGSEGVs in a row, both with the same signature:

```
Config::Lua::Objects::CLuaKeybind::push(lua_State*, CSharedPointer<SKeybind>)
  ← Config::Lua::CConfigManager::guardedPCall ← ::eval
```

It isn't the removal itself that crashes — a single `:remove()` in a probe ran
cleanly (100 → 99). What crashes is the first `hl.bind` AFTER a mass teardown:
`push` dereferences an `SKeybind` that is no longer valid. In other words,
`__rig.drop` leaves Hyprland 0.56.2's internal bind list in a state where the
next bind segfaults. `pcall` doesn't help — this is a process crash, not a lua
error.

**The way to fix it:** remove binds with `hl.unbind(combo)` instead of
handles; the registry already stores the combo string next to the handle, and
`contract-binds.lua` already works that way. There are three indirect
confirmations that `unbind` is safe: a probe (unbind, then 88 binds, no crash),
years of practice in the removed end4 rig (13 `unbind`s followed by 85 binds),
and `contract-binds.lua` itself. Test it in a SEPARATE headless Hyprland
instance, not in the live session: the two crashes above happened precisely
because the check ran on the working desktop.

---

## 2. The `require()` cache survives `hyprctl reload` (CLOSED 2026-09-12)

> **Closed by measurement: it doesn't.** The same probe checked it directly —
> after a reload both globals and `package.loaded` come back empty, because the
> lua state is recreated. What was observed in 2026-09 was the `hyprctl eval`
> path, which does share the state with the config; that's why
> `__rig.reset_modules()` is still called before loading a rig, and why
> `contract-binds.lua` still clears its own module.
>
> The text below is kept for the eval path, where the caveat still holds.

`hyprctl reload` doesn't re-read lua modules the session has already loaded:
`package.loaded` holds the copy from last time. Edits inside a rig's
`keybinds.lua` or the shared `hypr-shared` modules therefore "don't apply" until
a relogin.

It's worked around where it matters: `contract-binds.lua` does
`package.loaded["contract"] = nil` before loading, otherwise a new field in
`contract.lua` would arrive as `nil` and break the whole application. There's no
general fix, and it runs into #1 — a proper hot switch of binds would remove the
problem entirely.

---

## 3. `hyprctl binds` doesn't show the `mouse` flag

Under the lua provider, the `mouse` field in `hyprctl binds` output is always
`false` — even for a bind that was just created with `{ mouse = true }`.
Measured with a control experiment on 2026-09-06.

What this means for us: layout verification (`rigbinds-dump --verify`) can't
judge drag binds by this field, so the mouse binds in KEYBINDS.md §3.4 are
checked by combo only. Not our bug and not fixable here, but worth knowing —
otherwise the next attempt to "let verify check everything" will run into this
silently.

## 12. A rig's own Hyprland error points at rigger's file

Found 2026-11-28 by running public lua dotfiles through `Hyprland
--verify-config` (0.57.0), with and without rigger.

Hyprland reports a bad argument to `hl.bind`, `hl.env` and friends as an
error log line, not a Lua error, and names the location ONE frame up: the
function that made the call. rigger wraps those functions (`hl.env` in
`entry.lua` to remember the rig's environment, `hl.bind` in `rigbinds.lua` for
ownership and remaps), so the frame up is rigger's wrapper. A rig with
`hl.bind(..., { mouse = true, ... })` that Hyprland rejects shows up as
`rigbinds.lua:111: hl.bind: mouse is exclusive`, and the person blames rigger.

Measured on the same rigs without rigger: the same errors, at the rig's own
file and line. So it's the rig's error; only the location is wrong.

Not fixable by `pcall` or a tail call: the call doesn't raise, and a tail call
to a C function keeps the Lua frame. What would work is the wrapper checking
the arguments itself and reporting with `debug.getinfo(2, "Sl")`, which
duplicates Hyprland's validation and drifts from it. Left as is for now; when a
bug report quotes `rigbinds.lua:111` or `entry.lua` `hl.env`, look in the rig
first.

---

# History

The sections below describe closed debt. They're kept as a record of what it
was and why things were done this way — not as a task list.

## 4. Two sources of truth for one config (CLOSED 2026-09-03)

While the second rig was ilyamiro on hyprlang, the same settings — window
rules, animations, WM settings, switcher binds — existed twice, in two
languages, and were kept in sync by hand. The copies drifted apart twice: a
`fadeIn` that didn't make it across brought back the first-frame flash, and the
"single window → `gapsout` 20" rule landed in a rig with a different `gaps_out`
base and shrank the window instead of growing it.

Closed by removing the hyprlang branch: ilyamiro left, and serpantinum arrived
on the same lua provider as caelestia. There are no longer two languages for one
config, and no manual ports either. Tests didn't and couldn't cover this.

## 5. Hot switch as a source of complexity (CLOSED as a consequence)

Hyprland picks its config engine once at startup, so switching between rigs on
different engines was a workaround that cost dedicated code: provider detection
in every action, animations translated for both engines, wrappers around
`exec`, suppressing auto-reload. On top of that, `hyprctl reload` after a
cross-engine switch failed with `cannot open ~/.config/hypr/hyprland.lua`,
because the session remembers its config path while `active` already pointed at
a rig on the other engine.

All of that went away with the hyprlang rig: both rigs use the same engine, so
the switch is real. The cross-engine transition mechanics stayed in
`dotprofile` (`rig_engine`, `trigger_relogin`) in case such a rig shows up
again: then the transition honestly goes through a relogin instead of a
half-working hot swap.

## 6. Asymmetries with the ilyamiro rig (CLOSED: the rig is gone)

The right Shift that didn't work in its set; `misc.background_color` set only
in caelestia; the `__GL_VRR_ALLOWED=0` vs `misc:vrr = 1` contradiction. All of
it was about the removed rig.

## 7. end-4 as a third rig (CLOSED: rig removed 2026-09-02)

Its quickshell (a local March build) stopped starting after the system moved to
Qt 6.11.2, and supporting two incompatible quickshells side by side cost a
noticeable part of the complexity here: `OPTIONAL_LINKS`, branches in `rigdo`,
a separate matugen pipeline, its own dependency installer. The decision was to
narrow the switcher down to caelestia ↔ serpantinum.

A useful leftover: its `custom/keybinds.lua` did 13 `hl.unbind`s followed by 85
`hl.bind`s for years without crashing — one of the three indirect confirmations
in #1 that `unbind` is safer than handles.

## 8. `CONTESTED` linked unconditionally (CLOSED 2026-09-02)

`ensure_links` created a symlink for every directory in the list without
checking whether the active rig had it. If it didn't, a broken symlink was left
in `~/.config`, and anything writing there failed silently: end4 had no
`gtk-4.0`, yet its matugen rendered `gtk.css` into it, and the GTK4 theme never
applied at all.

The list is now called `LINKABLE` and is linked by presence, and a missing
directory from `REQUIRED` (currently just `hypr`) is a loud error of the `links`
stage. `dotprofile doctor` appeared as well. Requiring six directories from
every rig meant requiring it to be someone else's desktop — that was the real
mistake, and the broken symlink was only its symptom.

## 9. Package SDDM entries (CLOSED, moved to the personal repo)

The `hyprland` package put two entries into `/usr/share/wayland-sessions/` that
started the compositor bypassing symlink preparation; deleting them didn't
stick, because pacman silently overwrites `/usr/share`. It was fixed with
`NoExtract` in `/etc/pacman.conf` from `bootstrap.sh`.

Neither `bootstrap.sh` nor the SDDM entries are in this repository: they're
about how the session starts, which is personal dotfiles territory. The only
trace left here is `trigger_relogin` in `dotprofile`, which relies on the single
entry that reads the `active` symlink.

## 10. Local patch in serpantinum's submodule (CLOSED 2026-09-05)

Upstream's "Update" button in its guide piped `install/install.sh` straight
into `eval`, which runs `sudo pacman -Syyu --noconfirm` and lays its own config
over the existing one — that is, over a rig that lives through symlinks from
`active`. The button was repointed to the releases page, but an edit inside the
submodule doesn't survive `git checkout <new sha>`, and the debt was that the
patch was held in place by discipline alone.

Closed by `bin/rig-update`: patches live in `<rig>/patches/*.patch`, and
applying them is a mandatory part of the update procedure rather than something
to remember. On top of that, `rig-update` **checks the result** and fails with a
clear warning if a patch didn't apply: the disarmed button isn't a matter of
convenience, it's what keeps a third-party installer from wiping the rig.

Along the way the procedure became complete: `fetch` → changelog between the
pin and the target → check that the dirt in the submodule is exactly our
patches and nothing more → `checkout` → patches → the rig's `update.sh` hook →
write the version to `$XDG_STATE_HOME/<rig>/version` → restart the shell if the
rig is active.

## 11. Dead code and small stuff (OUTSIDE THIS REPOSITORY)

Unused functions in caelestia's `functions.lua`, two identical curves with
different names in `animations.lua`, `kitty` with redundant `opaque` and
`opacity override`, caelestia's gaps (`gaps_out 40` with `gaps_in 10` — 40 to
the edge, 20 between windows). All of this is inside the rig, i.e. in the
personal dotfiles repo; rigger knows nothing about the contents of rigs and
shouldn't.
