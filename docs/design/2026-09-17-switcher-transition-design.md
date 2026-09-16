# Design: the switcher — the frozen frame and the reveal

Date: 2026-09-17
Status: design approved; nothing implemented yet

This covers Surface 1 of the surfaces rework
(`docs/design/2026-09-12-surfaces-rework-design.md`), plus a rework of
the transition's visual language that the earlier brief did not anticipate.

The Binds/remap stream from that brief shipped in v0.3.0. The Rigs and Health
sections are still untouched.

## What is wrong today

Two separate problems that turn out to share one fix.

**The desktop thrashes.** The switcher's backdrop is `rgba(0.03, 0.06, 0.06, 0.55)`
— 55% opaque, with the blur coming from a Hyprland `layer_rule`. So while the new
rig's shell comes up, the half-assembled desktop is plainly visible through it:
the old bar disappears, the wallpaper flickers, the new shell arrives in pieces.

**The transition says nothing.** Nine stages are drawn as 46×14 rounded chips
joined by 2px lines, flying in from one side and settling into a cluster under the
rig's logo. It is honest — each chip moves only when its stage line really
arrived, no blind timers — but it reads as abstract decoration. Small pills and
thin lines do not say "your desktop is being replaced".

## The shape of the fix

Both problems disappear if the transition **is** the switch rather than a picture
next to it.

The screen holds two layers: a frozen photograph of the desktop you are leaving,
and the wallpaper of the rig you are going to. Each stage that lands advances the
boundary between them. By the last stage the photograph is gone and you are
looking at the new rig's wallpaper — at which point the overlay dismisses itself
and the real desktop, now assembled, is behind it.

No chips, no links. The boundary is the progress.

This is only possible because of the frozen frame, and the frozen frame is only
worth building because it makes this possible. They are one feature.

## Part 1 — the frozen frame

### When the photograph is taken

**At menu open, before the picker paints.** Not at switch start.

The switcher is itself a layer-shell window on the Overlay layer, so by the time
you press Enter it is already on screen — `grim` would photograph the picker. The
capture has to happen before anything of ours is drawn.

Measured on this machine (1920×1080, 2026-09-17):

| form | time | size |
| :--- | :--- | :--- |
| `grim` (default PNG) | ~55 ms | 468 KB |
| `grim -l 0` | ~19 ms | 6.0 MB |
| `grim -t ppm` | ~20 ms | 6.0 MB |

Use `grim -l 0`. Nineteen milliseconds is below the threshold where a menu feels
slow to open, and the file lives for seconds in `$XDG_RUNTIME_DIR`, which is
tmpfs — compressing it trades RAM we are not short of for latency we are.

### Where it goes

`$XDG_RUNTIME_DIR/rigger/frame-<output>.png`, one per output, **fixed names**.

Fixed rather than timestamped on purpose: the overlay is killed from outside
(pressing the bind again sends it a `pkill`), so it cannot be relied on to clean
up after itself. A fixed name is overwritten by the next run, which bounds the
cost at one frame per output rather than one per switch, forever, in RAM.

### One window per output

The overlay is a single `PanelWindow` today. It becomes `Variants` over
`Quickshell.screens`, one window per screen.

The screen's name from Quickshell is what goes to `grim -o` and into the file
name — the mapping is by name, never by index, because the two enumerations have
no reason to agree.

This cannot be verified on the author's hardware, which has one output. It is
built anyway, on the owner's call, and is the one part of this design that ships
unexercised.

### When the overlay may leave

Two different things end, and it matters which is which. The **photograph** is
consumed by the reveal in Part 2 — stage by stage, until none of it is left. The
**overlay** leaves when the new shell is actually up, which is a separate
question and the one this section answers.

The new shell is up when the set of layer surfaces stops changing.

Poll `hyprctl layers -j`, take the set of namespaces per output **excluding our
own `rigswitch`**, and treat it as settled when it has not changed for ~500 ms.
Then the overlay fades out and quits.

A switch whose stages all land before the layers settle leaves the reveal
finished and the overlay still up, showing the target wallpaper. That is the
correct thing to show while the shell is still arriving — it is what the desktop
is about to look like.

Ceiling: about 5 s after the `daemons` stage. A rig whose shell raises no layers
at all must not leave the overlay waiting forever.

### When it does not work

- **No `grim` on the system** — no frame. The switch is unchanged, and the
  transition falls back to today's translucent backdrop.
- **A capture fails on one output** — that output gets no frame; the others keep
  theirs. A failed screenshot must never affect the switch.

Nothing in this part may delay or alter the switch pipeline itself.

## Part 2 — the reveal

### The composition

Three layers, back to front:

1. the target rig's wallpaper, full-screen;
2. the frozen frame, full-screen, clipped to the un-revealed region;
3. the rig identity — logo and name — centred, unchanged from today.

`Rigs.qml` already exposes `wallpaper` for every rig as a `file://` URL, from
`rigger scan`. Nothing new has to be read.

The wallpaper must be loaded with an explicit `sourceSize` bounded by the
screen — one of the rigs on this machine ships a 2880×1800 image, and decoding it
at full resolution to draw it at 1920×1080 costs memory for nothing.

### What moves it

The boundary advances one step per stage that lands, out of
`root.stageOrder.length` — the same `stageState` that drives the chips today.

Keep that property exactly: **no blind timers.** A stage that has not reported
does not move the boundary. If the switch stalls, the reveal stalls, and that is
the honest thing for it to do.

### How a pair of rigs stays distinct

Today the entrance direction comes from the sign of the source and target
positions in `Rigs.list`, and the layout shape from the target's handwriting
(`RigIdentity.identityFor` → `grid` / `serpentine` / `drift`). Both ideas survive,
re-pointed at the boundary:

- **direction** — which side the reveal travels from;
- **handwriting** — the shape of the boundary's edge: a straight edge for `grid`,
  a wave for `serpentine`, a soft gradient for `drift`.

So A→B still looks different from B→A, and each rig still has its own feel.

### Failure

A stage reporting `fail` stops the boundary where it is and turns its edge to the
error colour. The switch's own result line still decides what happens next; the
reveal only has to make it obvious that the thing stopped, and where.

### A relogin

A cross-engine switch is cut off at the first symlink and produces almost no real
stages. Today the chips are dimmed so they do not lie about being nearly done.

The reveal must not lie either: it advances by one step — the same distance a
single landed stage would move it — and stops there, with the existing relogin
message carrying the explanation. A boundary that swept the screen would claim a
switch that did not happen.

### What is deleted

`src/switch/Assembly.qml` goes. The chips and links have no place in the new
composition, and keeping them "just in case" would leave two visual languages
competing in one screen.

## Part 3 — a rig that failed to load

A rig whose last load failed is worth marking in the picker. Today the only way to
find out is a terminal.

**This needs a change in `entry.lua` first.** `~/.local/state/rigger/last-error`
has four writers, and only two of them name a rig:

| line | what it writes | names the rig |
| :--- | :--- | :--- |
| `entry.lua:91` | `<module>.lua: <err>` — a rigger module failed | no, and it is not a rig |
| `entry.lua:218` | `<rig>'s remap table is broken…` | yes |
| `entry.lua:232` | the raw lua error from the rig's config | **no** |
| `entry.lua:236` | `no active rig selected` | no rig involved |

The one that matters most — a rig that failed to load — does not name it. The
switcher could only attribute the error by parsing file paths out of a lua
traceback, which is exactly the guessing this project forbids its surfaces.

So `entry.lua` gains a companion file, `~/.local/state/rigger/last-error-rig`,
holding one line: the name of the rig the error belongs to, or nothing when it
belongs to no rig. `last-error` keeps its current free-text shape for `rigger
doctor` and for a human reading it.

The picker then marks that rig, and says the error is there to be read — it does
not try to render a lua traceback in a switcher.

## Part 4 — search

The picker already holds exclusive keyboard focus, so search costs no new input
plumbing. Filtering follows what `src/kbm/` already does: filter as you type,
arrows and Enter act on the filtered list.

It appears only past a handful of rigs. With two declared, a search field is an
element on screen that can never earn its place.

## How this should be cut

Parts 1 and 2 are one plan and must not be separated: the frame with nothing to
reveal is a screenshot nobody asked for, and the reveal without a frame has
nothing to sweep away.

Parts 3 and 4 are independent of both and of each other. Part 3 carries a change
to `entry.lua`, which runs inside the live compositor at config load — it should
not ride along inside a plan whose subject is an overlay.

## Rules the work has to keep

- **English** in every file, comment, message and commit; no attribution
  trailers.
- **The surfaces never parse lua and never guess paths.** Everything arrives from
  a `bin/` command. Part 3 exists because honouring this rule required a change
  underneath rather than a clever parse on top.
- **Nothing may cost the way out.** `SUPER + SHIFT + D` and `SUPER + SHIFT + B`
  stay bound whatever breaks.
- **Nothing here may delay or alter the switch pipeline.** The frame, the reveal
  and the quiescence poll are all observers. A switch must complete identically
  with every one of them broken.
- **No blind timers in the transition.** The boundary moves on reported stages,
  and on nothing else. The two timers in this design — the 500 ms quiescence
  window and the 5 s ceiling — govern only when the frame *stops being shown*,
  never how far the reveal has got.
- **Rigs stay untouched.**

## Testing, honestly

The project's test suite was removed from the repository at v0.3.0. What remains
is `qmllint` over a generated module, which catches a reference to a property a
component does not have — and nothing else.

That gap is why three user-facing bugs in the Binds surface reached a release: a
`Delete` that destroyed a bind while typing, a hijacked `Ctrl+Z`, and an orphan
banner that fired for a rig that had merely failed to load. None of them was
findable by a linter.

So this design's verification is:

- **`qmllint`** for cross-component breakage;
- **the shell-side pieces** — capture, quiescence, the `last-error-rig` write —
  are testable without a compositor and should be exercised by whatever harness
  the project has at the time;
- **a written checklist run by hand**, covering at minimum: a switch with the
  frame present, one with `grim` removed from `PATH`, a stage that fails, a
  relogin, and that both surface combos still open their surfaces afterwards.

Anything claimed as working that only a person can see must say plainly that a
person has not yet seen it.
