# Design: the settings surface — Rigs and Health

Date: 2026-09-17
Status: design approved; nothing implemented yet

This finishes Surface 2 of the surfaces rework
(`docs/design/2026-09-12-surfaces-rework-design.md`). Its Binds
section shipped in v0.3.0. Its Rigs and Health sections were never started, and
without them `SUPER + SHIFT + B` is still a keybinds reference rather than
settings — which is the gap this design closes.

## What is wrong today

`SUPER + SHIFT + B` opens one screen: every rig's binds side by side, a filter,
a search, and rebinding. Everything else rigger knows about a rig is only
reachable from a terminal.

- **The registry is invisible.** `~/.config/rigger/rigs.conf` decides which rigs
  exist and where they live. Nothing on screen shows it, and nothing can change
  it.
- **`rigger doctor` is invisible.** It already answers "what does rigger see in
  each rig, which directories does it link, what is wrong with the registry, is
  `~/.config/hypr` rigger's, and what is lying around that belongs to nobody" —
  but only to a terminal. On screen it is the difference between "my rig is
  broken" and "my rig is broken *because*".
- **The window does not say there is anything else.** A person who opens it sees
  a table and concludes that is what the surface is.

## Navigation

A narrow column on the left: **Binds**, **Rigs**, **Health**.

The column exists as much to answer "what is here" as to move between panes.
Tabs across the top were the alternative and were rejected: the header already
carries the rig names, `editing: <rig>` and the divergence chip, and a fourth
thing there would crowd all of them.

**Health carries a badge when `doctor` found something.** Without it nobody
looks at a diagnostics pane until they already suspect trouble, which is exactly
too late. The badge is the only thing in this design that pulls attention rather
than waiting for it.

Cost, stated plainly: the binds table loses about 160 px of width. It is the
widest thing in the window and the one that will feel it.

## Part 1 — `rigger doctor --json`

**This comes first, and nothing in the Health pane can be written before it.**

`cmd_doctor` prints free text shaped for a terminal: aligned columns, `—` for
absent, prose for problems. A surface that parsed that would be reading a layout,
and the project's standing rule is that **surfaces never parse lua and never
guess paths** — everything arrives as data from a command. Parsing `doctor`'s
prose is the same mistake wearing different clothes.

So `doctor` gains `--json`, and the human output stays exactly as it is. The two
must come from one computation, not two: a second implementation drifts, and the
drift shows up as a surface that disagrees with the terminal about whether
something is wrong.

That is not a free requirement. `cmd_doctor` prints as it walks — it discovers a
rig and writes its lines before moving to the next. Serving both shapes means
gathering first and rendering second, which is a restructure of the function
rather than an added flag. Do it that way: the alternative is two walks that
agree today.

The JSON carries what the text carries — per rig: its path, the hypr directory,
the directories it links, whether it has `actions/`, whether it ships matugen
without a `theme/apply`; plus registry problems, whether `~/.config/hypr` is
rigger's, and files there that belong to no rig. Plus `last-error` from the last
load.

Exit status keeps its current meaning: non-zero when something is wrong. The
surface reads the JSON, not the status.

## Part 2 — the Rigs pane

The registry is `~/.config/rigger/rigs.conf` and it is **meant to be edited by
hand**. The pane edits that same file rather than a second store — a second store
is how a surface and a terminal start disagreeing about what exists.

Four actions:

- **Add a rig by path.** Validation is the registry's own: a folder is a rig when
  a Hyprland config is found in it, no deeper than three levels. Do not
  reimplement that test in the surface; ask the registry.
- **Rename.**
- **Exclude a directory** from what the rig hands over to `~/.config`
  (`~/.config/rigger/rigs/<name>/exclude`, one name per line).
- **Switch to a rig** from here as well.

### Rename, and the thing that turned out not to be a problem

Every rig on the author's machine arrives from a scan line — `rigs = ~/dotfiles/profiles`
— not from an explicit entry. So renaming looked impossible: there is no line to
edit, and the scan would keep producing the old name from the directory name.

The obvious fix was a new `skip` directive telling the scan to ignore a folder.
**That is not needed.** `lib/rigs.lua`'s `M.list` already dedupes by real path,
and an explicit entry already wins over a scanned one:

```lua
local replace = (not from_scan and not explicit[seen.name]) ...
```

Checked in both directions: whether the explicit line precedes or follows the
scan line, the explicit name survives and the scanned one is dropped. So a rename
is **one explicit line** — `NewName = /path/to/the/same/folder` — and the format
gains nothing new.

A rename is not only that line, though. The name is also the key for rigger's own
per-rig directory, so it has to carry:

- `~/.config/rigger/rigs/<old>/` moves to `<new>/` — that is where `exclude`,
  the remap table and anything else rigger knows about a rig lives;
- if the renamed rig is the active one, the active-rig state moves with it.

Nothing inside the rig's own folder is touched. That is the rule the whole
project is built on and a rename does not get to break it.

### Writing to `rigs.conf` safely

Follow what `lib/kbm.lua` already does for `contract.conf`:

- rewrite only the line being changed; comments, order and the other lines'
  spelling are part of a file a human edits;
- write to a temporary, parse it, and only replace the real file once parsing
  succeeded.

A broken `rigs.conf` is a desktop with no rigs. It is worth the copy.

## Part 3 — the Health pane

What `doctor --json` reports, on screen:

- per rig: where it is, its hypr directory, the directories it links, and the two
  warnings `doctor` already emits (no `actions/`, matugen without `theme/apply`);
- problems in the registry itself — a declared folder that is not a rig;
- whether `~/.config/hypr` is rigger's;
- files in `~/.config/hypr` that belong to no rig;
- `last-error` from the last load.

A problem is worth reading, so a problem is worth showing whole. Truncating a lua
traceback to fit a row is how a diagnostics pane becomes decoration.

The pane is read-only. Every fix `doctor` implies — run `rigger install`, remove
a stray file, fix a declared path — either belongs to the Rigs pane or is a
terminal's job, and a button that half-fixes something is worse than a sentence
saying what to run.

## Rules the work has to keep

- **English** in every file, comment, message and commit; no attribution
  trailers.
- **The surfaces never parse lua and never guess paths.** Part 1 exists because
  honouring this required a change underneath rather than a clever parse on top.
- **Nothing may cost the way out.** `SUPER + SHIFT + D` and `SUPER + SHIFT + B`
  stay bound and keep opening their surfaces whatever breaks.
- **Rigs stay untouched.** Everything rigger knows about a rig that the rig does
  not carry itself lives in `~/.config/rigger/rigs/<name>/`.
- **The registry stays hand-editable.** Anything the surface writes, a person
  must be able to read, understand and undo in a text editor.

## Testing, honestly

The test suite was removed at v0.3.0. What exists is `tests/qml_lint.sh`, which
builds one module per source directory and catches references to properties a
type does not have.

It is worth knowing what that did not catch on the previous branch: a `Behavior`
attached to a `readonly` property, which in Qt 6.11.2 is a hard load error rather
than a warning. The linter reported the file as `ok`; the surface would not have
opened at all. It was found by an agent that **loaded** the component instead of
reading it, after five review passes had missed it.

So for this work:

- **`doctor --json` is testable without a compositor** and should be exercised
  directly — it is a command with an output you can read.
- **The `rigs.conf` writes are testable without a compositor**, on fixture files
  in a sandbox. They are also the highest-risk thing here: a bad write costs a
  desktop its rigs.
- **The QML gets `qmllint`, and then a person.** Any plan for this must include
  loading the changed components offscreen — not just linting them — because that
  is the check that would have caught the last branch's worst defect.
- **A written checklist run by hand** covers the rest.

Anything claimed as working that only a person can see must say plainly that a
person has not yet seen it.

## How this should be cut

**Part 1 is its own plan.** `doctor --json` is a CLI change with no QML in it, it
is testable on its own, and the Health pane cannot start without it.

**Parts 2 and 3 are one plan.** They share the sidebar, and building the sidebar
twice is worse than building either pane twice.

## Not in scope

- **The binds table's visual rework.** Separately proposed, not specified here:
  showing what a bind *does* rather than its raw dispatcher, grouping by meaning
  rather than by combo, the drawn keyboard as a primary view, folding rows where
  the rigs agree. None of it is decided.
- **Marking a failed rig in the switcher** (`last-error-rig`, from the
  2026-09-12 spec's Part 3). It is a change to `entry.lua`, which runs inside the
  live compositor at config load, and does not belong in a plan about a surface.
- **Making the surfaces' own combos configurable** (the 2026-09-12 spec's "The
  surfaces' own keys"). Still open, still small, still touching the two places
  that guard the way out.
