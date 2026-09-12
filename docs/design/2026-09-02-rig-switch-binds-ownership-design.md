# Design: the switch applies the whole rig — bind ownership and stages

Date: 2026-09-02
Status: partially implemented, the `binds` stage is disabled

> **Correction after implementation.** The registry, the contract and the
> stages are written and work. The `binds` stage in `cmd_switch` is
> **disabled**: tearing a set down through `HL.Keybind:remove()` handles crashes
> the compositor — two SIGSEGVs with the signature `CLuaKeybind::push` ←
> `guardedPCall` ← `eval`. The "Switch" section below describes mechanics that
> are unsafe on Hyprland 0.56.2 in one detail: binds must be removed with
> `hl.unbind(combo)`, not through handles. The registry is ready for that — it
> stores the combo string next to the handle.
>
> It also follows that the phrase "every removal in pcall" below gives a false
> sense of safety: `pcall` catches lua errors, and here the process crashes.
>
> And a separate lesson: both checks ran on the working desktop, so every
> mistake cost a session. This kind of thing has to be tested in a separate
> headless Hyprland instance.
>
> Details and the path to a fix — `docs/tech-debt.md` #8.

Closes `docs/tech-debt.md` #8 (binds don't follow the rig) and #9 (`CONTESTED`
links unconditionally). The first substantial piece of work from the
2026-09-02 session handoff (deleted); the order of pieces is
E → **B** → C → A → D, see there.

## Problem

In its hot branch, `cmd_switch` applies three layers of the target rig: colors,
animations, window rules. Binds aren't among them. After a caelestia ↔ end4
switch without a relogin you're sitting in the new rig with the old keys —
`dotprofile` honestly prints that, but the promise of a hot switch isn't kept.

The naive fix doesn't work. Measurements on a live session (Hyprland 0.56.2,
`configProvider: lua`, 2026-09-02):

| What was checked | Result |
| :--- | :--- |
| `hyprctl eval` shares the lua state with the config | yes — `package.loaded` contains `hyprland.keybinds`, `hypr-user`, `scheme.current` |
| globals survive between `eval` calls | yes |
| `hl` can be patched | yes, a plain table (`type(hl) == "table"`) |
| `hl.bind` from `eval` creates a live bind | yes, `99 → 100` |
| an `HL.Keybind` handle can be removed | yes, `:remove()` gave `100 → 99` |
| `hl.unbind("SUPER + F14")` by string | yes, `100 → 99` |
| `dofile` of a rig's `keybinds.lua` from `eval` | yes, `ok=true`; `require` resolves via `package.path` → `~/.config/hypr` |
| a repeated `hl.bind` replaces the previous one | **no — it stacks**, `99 → 187` |

The last row is the crux: applying the target rig's binds on top means getting
two sets at once, where the other rig's combos keep firing. Tearing down the
previous set is mandatory, and that's the main requirement for the solution.

## Relation to the 2026-07-17 spec

`2026-07-17-rig-hotswitch-shared-binds-design.md` claims the opposite: binds are
a shared source, loaded once at startup, and **not touched on a switch**. That's
not a contradiction but a split by layers that the other spec only did halfway.

Its key insight is right and stays: contract binds (KEYBINDS.md §2 — one combo
across all rigs, `rigdo` routes by `profiles/active`) don't need touching on a
switch, they already give the right result instantly.

What doesn't stay is its compromise in section C — "a rig's unique binds are
loaded at startup and silently don't fire in another rig, acceptable". That's
exactly what is fixed here.

Also, its consolidation was left unfinished: in caelestia the contract lives in
`.config/caelestia/hypr-user.lua`, while `profiles/end4/hypr/custom/keybinds.lua`
declares itself in its own header a "port of the CROSS-RIG CONTRACT" — that is,
a second copy. That's tech-debt #1 inside the lua pair, and without closing it
"ownership" can't be defined: it's unclear whether a bind in front of us is a
contract bind or a rig bind.

## Solution

Two layers with different fates on a switch:

- **`shared`** — the §2 contract and system-wide keys (volume, brightness).
  Loaded once at session start, never touched on a switch.
- **`<rig name>`** — everything unique. On a switch the old set is removed and
  the new one is added.

To make this workable, we need bookkeeping: which bind belongs to whom.

### The ownership registry

A shared module, `.config/hypr-shared/rigbinds.lua`, is included with a single
line at the top of every rig's `hypr/hyprland.lua` and **wraps `hl.bind` for the
whole session**:

```lua
__rig.own(owner, fn)  -- run fn, attributing every bind it creates to owner
__rig.drop(owner)     -- :remove() every handle of owner, clear the list
```

Wrapping at the `hl.bind` level rather than at the file level gives the main
benefit: the 359 lines of upstream defaults in
`profiles/end4/hypr/hyprland/keybinds.lua` land in the registry by themselves,
without a single edit to end4's files. Their owner is `end4`, so when switching
away they're removed instead of left hanging.

`hl.unbind` is wrapped too, and not for symmetry's sake.
`profiles/end4/hypr/custom/keybinds.lua:35-51` removes 13 conflicting ii combos
with exactly that. Without the wrapper, a removed bind would leave a dead handle
in the registry, and `drop` would later call `:remove()` on it. The wrapper
strikes the handle off the owner's list; on top of that, `drop` must tolerate
dead handles (`pcall`) — a single failing handle must not abort tearing down the
rest of the set.

The prelude goes on the first line of the entry point, otherwise binds created
before it would have no handles and couldn't be removed.

### The switch

```lua
__rig.own("<new>", function() dofile(".../<new>/hypr/hyprland/keybinds.lua") end)
-- and ONLY if loading succeeded:
__rig.drop("<old>")
```

The order is exactly this. If `dofile` fails halfway, the old set is still
alive and the partially applied new one is rolled back; there's no scenario
with a half-dead keyboard. The reverse order opens that hole.

A flat `binds-runtime.lua` per rig — like `animations-runtime.lua` and
`rules-runtime.lua` — is **not introduced**. `dofile` of the real `keybinds.lua`
works (checked), and the `require("variables")` inside resolves through
`package.path`, which points at `~/.config/hypr` — a symlink the `links` stage
has already moved to the target rig. A second source of truth isn't needed
here, and adding one would recreate tech-debt #1 in a new place.

The catch: `package.loaded` caches `variables`, `hyprland.functions`,
`scheme.current` from the **old** rig, and `dofile` would pull in the wrong
values. So `__rig.drop` must also clear `package.loaded` of everything that
isn't the lua stdlib (`_G`, `coroutine`, `debug`, `io`, `math`, `os`, `package`,
`string`, `table`, `utf8`).

### Switch stages

The hot branch of `cmd_switch` currently does seven things in no clear order,
three of them through `apply_*`, each best-effort with `|| true` — a failing
stage is invisible. We bring them into one explicit ordered list that becomes
the single answer to "what does switching a rig mean":

| # | Stage | Does |
| :-- | :--- | :--- |
| 1 | `links` | `ensure_links`; `CONTESTED` **by presence** (#9), `OPTIONAL_LINKS` as now |
| 2 | `binds` | the registry above |
| 3 | `colors` | `apply_rig_colors` |
| 4 | `animations` | `dofile animations-runtime.lua` |
| 5 | `rules` | `dofile rules-runtime.lua` |
| 6 | `daemons` | old rig's `session.sh stop` → new rig's `start` |
| 7 | `state` | `profiles/active`, `.last-lua` |

The order isn't arbitrary. `links` comes first — everything else reads through
`~/.config/*`, including the `package.path` the `binds` stage uses to resolve
`require`. `colors` comes **before** `daemons` so the new rig's shell starts
with its own scheme instead of recoloring in front of you; piece C will plug in
here too. `daemons` is second to last as the slowest.

Every stage prints `stage <name> ok|fail` to stdout. Two reasons: failures stop
being silent, and piece D gets an honest source for the "the rig assembles
piece by piece" animation — the overlay reads real stages instead of blind
timers (`shell.qml` currently counts down a `holdTimer` of 2000 ms and a
`capTimer` of 2500 ms).

### `CONTESTED` by presence (#9)

A missing directory means different things for `CONTESTED` and
`OPTIONAL_LINKS`. For an optional one it's normal. For a required one it's a
breach of the rig contract, which today silently turns into a broken symlink and
a lost theme: that's how end4 lost its GTK4 theme entirely, because there was no
`gtk-4.0` directory while its matugen rendered `gtk.css` into it (fixed in
`ba3d349` locally, not structurally).

We link by presence; a missing required directory is a loud error of the
`links` stage, not silence.

## Verification

The domain looks untestable ("needs a live session"), but that's only true for
acceptance.

**Unit.** `hl` is a plain table, so in a `luajit` harness a stub replaces it. We
load `rigbinds.lua` and each rig's real `keybinds.lua` and check the
bookkeeping:

- how many binds each owner has after loading;
- `drop(owner)` brings the owner's count back to zero;
- `shared` survives any `drop`;
- a `dofile` that fails halfway doesn't leave a half-applied set;
- `drop` clears `package.loaded` down to the stdlib.

No Hyprland, runs like a normal test. It catches exactly the regressions that
would otherwise be found with the keyboard.

**Rig contract.** `dotprofile doctor`: every rig has all `CONTESTED`
directories; after a switch there are no broken symlinks in `~/.config`. This is
the very test #9 asks for.

**Live acceptance.** The cycle `caelestia → end4 → caelestia`, after which
`hyprctl binds -j | jq length` returns to the baseline 99 instead of growing.
The probe showed that without teardown the set stacks up to 187 — the same
counter catches the regression.

The spot check is phrased by **command**, not by the presence of a key:
`SUPER+O` is taken in both rigs by different things (caelestia —
`caelestia resizer pip`; end4 — `quickshell:regionSearch`), so "the key
disappeared" is the wrong criterion here. After switching to end4,
`hyprctl binds` must not contain a single dispatch like `caelestia …`, and
symmetrically back — not a single `quickshell:*`.

### Side finding: end4 has `SUPER+O` twice

`SUPER+O` isn't in the unbind list in `custom/keybinds.lua:35-51`, yet it's bound
twice: `hyprland/keybinds.lua:29` (ii, `sidebarLeftToggle`) and
`custom/keybinds.lua:187` (ours, `regionSearch`). The custom file's header
assumed a rebind replaces; the measurement above showed it **stacks**, so in an
end4 session both actions fire. Not observed live — that needs a switch into
end4; the prediction follows from the confirmed stacking.

Fixed by adding `SUPER + O` to the same unbind list. It has nothing to do with
the registry mechanics, but it was found through it and gets fixed along the
way — and it's a ready-made case for the unit test "no two handles on one combo
in a rig's set".

## Changes by file

| File | What |
| :--- | :--- |
| `.config/hypr-shared/rigbinds.lua` | new — the `__rig.own/drop` registry |
| `.config/hypr-shared/contract-binds.lua` | new — §2 contract + volume/brightness, owner `shared` |
| `profiles/caelestia/hypr/hyprland.lua` | prelude on the first line |
| `profiles/end4/hypr/hyprland.lua` | prelude on the first line |
| `.config/caelestia/hypr-user.lua` | `require` of the shared contract instead of its own copy |
| `profiles/end4/hypr/custom/keybinds.lua` | remove the manual contract port, keep what's unique to end4 |
| `bin/dotprofile` | stages, `apply_rig_binds`, `CONTESTED` by presence, `doctor` |
| tests | a harness with an `hl` stub |

## Out of scope

- Revisiting **what the binds should be** —
  `2026-07-18-unified-keybinds-variants.md`, whose "Open" section isn't closed.
  This is only about the current ones not following the rig. Fixed
  independently.
- The color pipeline (piece C): shared matugen outputs, per-rig wallpaper
  state, forced GTK/Qt reloads.
- The ilyamiro → serpantinum migration (piece A). Until then, switching to
  ilyamiro stays a cross-engine relogin, and the `binds` stage doesn't run there
  at all — the relogin gives a clean set anyway.
- The overlay redesign (piece D). Only the `stage <name> ok|fail` contract that
  D will feed on is here.
- SDDM entries (piece E) — a separate, independent small thing.

## Risks

- **The prelude must come first.** Any bind created before it can't be removed.
  Caught by a unit test on owner counts: the sum over owners must equal the
  total number of binds.
- **end4 upstream changes `hyprland.lua`.** The prelude is our line in their
  file, and a port from upstream (piece 3 of the handoff) would wipe it. Noted
  in the rig's `NOTES-install.md`.
- **`__rig.own` isn't reentrant.** A nested call (a rig file requiring a shared
  one that binds itself) would attribute binds to the wrong owner. Explicitly
  forbidden: the contract loads with its own call at the top level.
