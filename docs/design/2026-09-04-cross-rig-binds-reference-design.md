# Design: a keybinds reference across all rigs

Date: 2026-09-04
Status: design approved, implementation not started

Replaces the hand-written `KEYBINDS.md` with a live surface. Builds on the
ownership registry from `2026-09-02-rig-switch-binds-ownership-design.md` and
the rig contract from `2026-09-04-rig-contract-implementation.md`.

## Problem

`KEYBINDS.md` already is a keybinds reference for both rigs, but a hand-written
one. Its header is honest about what that costs:

> **Checked 2026-09-04.** caelestia was measured live (`hyprctl binds` → 99
> binds, 94 unique combos). serpantinum was derived from code — it can only be
> measured live from inside its own session.

Two problems, both structural.

**You can't measure both rigs at once.** `hyprctl binds` only shows the rig
you're sitting in. The inactive rig's set isn't loaded anywhere. So half the
document is derived from reading code, and its accuracy depends on someone
having re-read the files recently.

**The document goes stale silently.** Editing `keybinds.lua` doesn't fail a
test, doesn't change any command's output, and doesn't mark `KEYBINDS.md` as
outdated in any way. The drift is discovered with the keyboard, weeks later.

The practical cost isn't "inaccurate documentation", it's **relearning**. The
whole rig switcher was started so muscle memory carries over; right now there's
no way to check where it stopped carrying over.

## What we're building

A screen surface: a "combo × rig → action" table with search and a filter for
differences. It opens with its own combo in the middle of work. The data is
read from the rigs' code, inactive rigs included.

The main scenario, as set by the user: **"no relearning"** — seeing where the
rigs diverged.

Editing binds is **not** part of this work, see "Not in the first version".

## Architecture

Three nodes, two boundaries:

```
profiles/<rig>/hypr/hyprland.lua
        │  dofile under an hl stub
        ▼
  ┌──────────────┐   JSON    ┌─────────────┐
  │  extractor   │ ────────► │   surface   │
  │  lua + stub  │           │   QML       │
  └──────────────┘           └─────────────┘
        ▲                          ▲
   twins from the rig       Palettes/Tokens
                            (shared module)
```

The JSON boundary isn't decoration. The extractor is tested on plain lua with
no compositor and no Qt; "is it drawn correctly" is tested separately. QML never
parses lua.

### The `hl` stub moves into the project

`tests/support/hl_stub.lua` becomes a project component, and the tests start
depending **on it**. The reverse order would create a second implementation of
bind reading, and the two would drift apart.

The stub is calibrated against live measurements from 2026-09-02 (Hyprland
0.56.2): a repeated bind stacks (`99 → 187`), `:remove()` removes (`100 → 99`),
`hl.unbind` addresses by string. That calibration is its value and isn't
touched during the move.

## Extractor

`bin/rigbinds-dump <rig>` → JSON on stdout.

### Entry point

One convention for all rigs: `profiles/<rig>/hypr/hyprland.lua`. It describes
its own load order — the `rigbinds.lua` prelude on the first line, the rig's
set, the contract last (caelestia:88, serpantinum:51).

We **don't** add a manifest to the rig: the entry point already is the manifest.
`rig_entrypoint_test.lua` loads it under the stub for both rigs and is green,
i.e. the method was proven before work started.

### Stub improvement: call arguments

Today the stub hands back a callable placeholder at any depth and **throws the
arguments away**:

```lua
hl.dsp.exec_cmd(rigdo .. "launcher")   →  <hl.dsp.exec_cmd()>
```

The "what it does" column — the very one the menu is built for — would be empty
for every bind. So `__call` has to remember its arguments and render them:
primitives as they are, option tables expanded, nested placeholders as
`<hl.…>`.

**Strictness isn't relaxed.** The stub is deliberately stricter than reality: a
namespace (`hl.dsp`, `hl.dsp.workspace`, …) can't be called. Without that it let
through a class of mistakes that in a live session broke the whole config and
hid half of the binds. The improvement keeps that rule; the five tests in
`rig_keybinds_test.lua` must stay green.

### Output format

```json
{ "rig": "serpantinum",
  "partial": null,
  "binds": [
    { "keys": "SUPER + ALT + M", "dispatcher": "exec_cmd(~/rigger/bin/rigdo music)",
      "owner": "shared", "action": "music", "source": "contract" },
    { "keys": "SUPER + Z", "dispatcher": "exec_cmd(feishin)",
      "owner": "rig", "action": "music", "source": "twin" }
  ] }
```

- `owner` — from the `__rig.own` registry, for free.
- `action` is filled in two ways: a contract bind is recognized by a
  `rigdo <name>` call in the dispatcher, a rig bind by the twins file. Neither
  case involves guessing.
- `partial` — the error text if `dofile` failed halfway; `null` if the set loaded
  completely.

### Combo normalization

The key is stored as written (`"SUPER + SHIFT + D"`) and compared normalized:
case, spaces, modifier order. Otherwise `SUPER+SHIFT+D` and `SHIFT + SUPER + D`
would land in different table rows, and the surface would show a difference that
doesn't exist.

## Twins

Meaning is assembled in three layers. The menu doesn't lie in any state.

| Layer | Where the knowledge comes from | Lies? |
| :--- | :--- | :--- |
| Contract | 13 actions, "same meaning" declared by construction | no, for free |
| Declared twins | the rig says: my `music` action is on `SUPER + Z` | no, declared by hand |
| Raw truth | everything else — the combo and dispatcher literally | no, it doesn't merge anything |

A heuristic on the dispatcher's tail (`toggle launcher` == `toggle launcher`) is
allowed **only as a hint at the moment of declaring a twin**, never as a claim
on screen.

### Format

`profiles/<rig>/twins`, lines of `<action> <combo>`:

```
music     SUPER + Z
guide     SUPER + T
wallpaper SUPER + SHIFT + N
```

Two rigs that declare the same name are twins. Growth is linear: a third rig
writes its own lines without looking at anyone. Storing this in the switcher's
config would mean pairs of combos, i.e. O(n²), and would give the switcher back
knowledge of rig names — against §6 of the contract.

Names aren't limited to the thirteen contract actions: `pip SUPER + O` in both
rigs links them even though the contract knows nothing about pip.

### A second consumer: `rigdo`

Twin knowledge already exists — by hand, in the hint strings of `bin/rigdo`:

```
bin/rigdo:25  "wallpaper picker: caelestia uses its own scheme, see SUPER+SHIFT+N"
bin/rigdo:33  "no music widget in caelestia (feishin: SUPER+Z)"
bin/rigdo:65  "no guide in caelestia (keybinds: SUPER+T)"
```

Step 1 of the contract removes the 13-branch `case`, and these strings go with
it. The `twins` file gives them a home: no `actions/<action>` → look in `twins`
→ "music is on `SUPER + Z`" → otherwise a generic "not available here". `rigdo`
stays eight lines long and still doesn't know rig names.

## Surface

A separate quickshell configuration next to the switcher.

### One screen with a filter

```
combo              caelestia              serpantinum
SUPER + Q          close window           close window          =
SUPER + O          resizer pip            region search         ≠
SUPER + ALT + M    ⚠ none (→ SUPER + Z)   music                 ≈
SUPER + Z          feishin                —                     ·
```

| Mark | Meaning | Based on |
| :-- | :--- | :--- |
| `=` | the same thing | contract, twin, or the dispatchers match literally |
| `≠` | diverged | both have the combo, the actions differ |
| `≈` | the action exists, but on another combo | the `twins` file |
| `·` | only one rig has it | |

The "only `≠` and `≈`" filter is the main screen for the "no relearning"
scenario. The same widget without the filter is the full reference. Default
sort: `≠` on top.

We don't build two separate screens: it's one table with a filter.

### Interaction

A sticky window with keyboard focus. `Esc` closes it, typing filters right away
— by combo and by action text.

That's the reason for a separate surface: the switcher's model is "press, hold,
release", and a table with search is incompatible with it. Putting it into
`shell.qml`, which is already 21 KB, would glue two different windows into one
file.

### Opening

Its own combo from the free ones, declared in `contract-binds.lua` under the
`shared` owner, calling the surface **directly, bypassing `rigdo`** — like the
switcher's `SUPER + SHIFT + D`. It's a project surface, the same in any rig;
there's no rig action here, and no fourteenth contract action is added.

### Data

On opening it runs the extractor over all rigs. The active rig is read **the
same way** as the inactive ones — one code path, not "hyprctl for this one, lua
for that one".

No cache until we've measured: `dofile` of a set on plain lua is cheap, and a
cache invalidated by mtime is state that can go stale. If there's a noticeable
pause when opening, we'll decide then, separately.

### Shared module

`Palettes.qml` and `Tokens.qml` move out of `.config/quickshell/rigswitch/` into
a shared directory; both surfaces import from there. Without that, the second
surface would either copy the tokens or pull in all of `rigswitch`.

## Errors

**Degrade per column, not per screen.** If a rig's set fails under the stub, its
column shows the error and the other rigs are still drawn. There's never an
empty screen.

**A partial load must be visible.** A `dofile` that fails halfway gives fewer
binds than there are, and silently looks like "the rig doesn't have this combo"
— that is, like a false difference, exactly the kind of lie the surface isn't
allowed to tell. A line "set loaded partially: <error>" goes above the column.

**A twin for a combo that isn't in the set** is a typo in the declaration and is
shown as a problem, not silently ignored.

**No `twins` file** is a normal state, not an error.

**A rig directory from the config doesn't exist** — a loud error, following
`CONTESTED` (#9): a missing required thing is a contract breach, not a reason to
keep quiet.

## Testing

| What we check | With |
| :--- | :--- |
| the stub renders dispatcher arguments | new unit test |
| the stub didn't weaken: namespaces still can't be called | existing unit test, must stay green |
| the extractor gives a non-empty set for both rigs | lua unit test, no Qt |
| 13 contract binds are recognized as actions | unit test |
| twins land in `action`; a broken twin is visible | unit test |
| normalization: `SUPER+SHIFT+D` == `SHIFT + SUPER + D` | unit test |
| a partial load shows up in `partial` | unit test |
| accuracy anchor: caelestia matches the live measurement | a `--verify` flag against `hyprctl binds` while the rig is active |
| the new surface lints | extend `qml_overlay_test.sh` |

The anchor deserves an explanation. `KEYBINDS.md` records that the code
derivation matched caelestia's live measurement **exactly, 92 of 92** (only
`Caps_Lock` and `Num_Lock` differ — the shell's indicator binds). That proves the
method. The `--verify` flag turns a one-off check into a repeatable one.

## Not in the first version

- **Editing binds.** Separate work, and it gets cheaper after step 1 of the
  contract: "add an action" becomes "drop a file into `actions/`" instead of
  editing a `case`.
- **Dead binds** (a rig bind under a contract one). The contract removes such a
  combo with `hl.unbind` at load time, so it's no longer in the set; showing it
  would require the stub to record removals. A real feature, but that's an
  audit, and a reference was chosen.
- **Comparison with `hyprctl binds` in the UI.** Lives as an extractor flag for
  tests.
- **Deleting `KEYBINDS.md`.** The document stays until the surface covers its
  sections; its fate is decided afterwards.

## Order of work

1. Stub: argument capture. Existing tests green.
2. Extractor: entry point, JSON, combo normalization, `partial`.
3. Twins: format, reading by the extractor, reading by `rigdo`.
4. Shared token module.
5. Surface and the opening combo.

Items 1–3 deliver value without QML: `rigbinds-dump` already answers "what does
the other rig have on this combo". Item 3 also rescues the hint strings that
would otherwise die in step 1 of the contract.

## Open questions

- **Which combo opens it.** Pick from the free ones during implementation.
- **Where the shared QML module physically lives** and how the import path is
  set up. Decided in item 4.
- **The rig list**: the extractor takes it from `profiles/*` or from the project
  config. Depends on when discovery from the config happens; until then, as now.
