# Settings surface: the visual language

**Goal:** Make `SUPER + SHIFT + B` carry the shape and the motion of
serpantinum's own settings menu, while it goes on being painted with whichever
rig is active.

This is Part A of two. Part B — the drawn keyboard as the binds pane's primary
view, with a layout picker and in-place rebinding — is a separate spec, written
after this one lands. The order is deliberate: the keyboard is a large new
component, and building it in the old language and restyling it afterwards is
the same work twice.

## The decision this spec turns on

"Like serpantinum" splits into two things that are not the same request.

Rigger paints its surfaces with the **active rig's** palette: `Tokens.c` reads
the scheme of whatever rig is on, and the twelve names it may use are the
twelve that scheme carries. That is not incidental. It is why the switcher and
the settings window look native in caelestia and native in serpantinum, rather
than looking like a third project that showed up.

Taking serpantinum's colours would end that. Taking its **form** — the way the
sidebar is laid out, the way the selection moves, the way the window arrives —
does not.

**So: serpantinum's form, the active rig's colours.** Every colour below is one
of the twelve. `ThemeBackend.mauve` becomes `Tokens.c.primary`; `surface0` and
`surface1` become `surfaceContainer` and `surfaceContainerLow`.

## What is being copied, and what it replaces

Measured against `dotfiles/profiles/serpantinum/shell/src/quickshell/guide/GuidePopup.qml`
on 2026-09-23.

### 1. The selection moves instead of blinking

Theirs: one `Rectangle` sits behind the tab column and animates `x`, `y`,
`width` and `height` to wherever the current tab is, each through a
`Behavior { NumberAnimation { duration: 300; easing.type: Easing.OutQuint } }`.
The rows themselves are transparent at rest and only fill on hover.

Ours today: each `SidebarEntry` paints its own background, and "current" is a
`ColorAnimation` from one fill to another. The selection appears in its new
place rather than travelling there.

This is the single biggest difference on the eye, and it is what the rest of
the work hangs off: the highlight has to leave `SidebarEntry` and become one
object owned by the sidebar, positioned from the current entry's geometry.

### 2. A press answers

`scale: 0.98` while pressed, back through `NumberAnimation { duration: 250;
easing.type: Easing.OutQuint }`. We have no press feedback at all today.

### 3. The window arrives in pieces

Theirs, on open: the panel scales `0.95 → 1.0`; the sidebar slides in from
`-30px`; each tab slides in from `-24px` on its own delay (`idx * 0.04`,
eased). Ours fades the whole panel in on `opacity` and nothing else.

The stagger is the point — it reads as the window assembling rather than
appearing, which is the same handwriting the switcher already uses when a rig
assembles. Three entries is few enough that the delays must be short or it
looks slow; `idx * 0.04` over a `durSpring`-length run is the starting point,
to be judged on screen.

### 4. A wider sidebar, with an icon

190px, rows 44px tall: icon, name, and the shortcut under the name.

Not their 260. Their popup is far wider than ours. At our panel's 860px cap,
minus its 22px margins and the 18px between sidebar and pane, there are 816px
to divide: 260 would leave the binds table 538px, and that table is already the
widest thing in here. 190 leaves it 608px — thirty less than the 638 it has
today.

## Icons, and the assumption we are not allowed to make

Their sidebar uses nerd-font glyphs, drawn in `ThemeBackend.fontFamily`
("Adwaita Mono"). They can assume that font: it is their rig.

Rigger cannot. It is a tool for other people's rigs — it does not assume where
a rig keeps its hypr directory, and it may not assume a font either. A missing
glyph is not a missing icon; it is a tofu box in the sidebar of every machine
that does not have the font.

**So the glyphs are conditional on finding a font that can draw them.** At
startup, scan `Qt.fontFamilies()` for a family matching `/nerd/i` and use the
first one for the icon `Text` only. Find none, and the entries show name and
shortcut alone, laid out as if the icon column were not there. Nothing else
changes and nothing breaks.

Verified on 2026-09-23: `Qt.fontFamilies()` is available to QML in Qt 6.11.2
and returned 668 families on the author's machine, 11 of them nerd fonts. The
check is a string match over a list, run once.

Three glyphs are needed — one per pane. They are chosen in the
implementation; what this spec fixes is that their absence costs nothing.

## What is deliberately not taken

- **Subtabs.** Theirs indent 26px under an expanded tab and are how Display and
  Bar hold two views each. We have nothing to put in one: Part B puts the
  keyboard above the list in a single binds pane, not behind a subtab. Building
  the mechanism now would be building it for a use that was already decided
  against.
- **`Scaler.s()`.** Every number in their popup goes through a DPI scaler.
  Rigger has none, anywhere. Adding one is a change across every surface, not a
  sidebar change, and it does not belong to this work. Noted as unfinished, not
  as done.
- **Their colours.** See the decision above.

## Files

| File | What happens to it |
| :--- | :--- |
| `src/kbm/SidebarEntry.qml` | Rewritten. Loses its own background and its `Behavior on color`; gains the icon slot, the press scale, and the intro offset. What it paints at rest becomes nothing. |
| `src/kbm/shell.qml` | The sidebar column gains the moving highlight behind it, the width change, and the intro animations. |
| `src/kbm/Tokens.qml` | Two durations: the highlight's 300ms and the press's 250ms. Neither exists — `durEffects` is 200 and `durDecel` is 400. No curve token: `Easing.OutQuint` is built in, unlike the bezier arrays the existing tokens carry. Nothing removed. |
| `src/kbm/Icons.qml` (new) | A singleton holding the font-family lookup and the three glyphs, so the answer is computed once rather than per entry. |

The three panes are not touched. This is the frame, not what is in it.

## How it is checked

`tests/qml_lint.sh` sees references to properties a type does not have, and
nothing else. Every component also gets loaded offscreen against stubs — that
is what caught both bugs in the previous branch, one of which
(`Doctor.data` resolving to the object's default property) qmllint called
healthy. The load harness must cover `SidebarEntry` with its required
properties supplied, and `Icons` with and without a nerd font found.

Motion, colour and layout are not machine-checkable here. They go into a
handover checklist, alongside the one from the panes work, and are judged at a
real keyboard.

Two things the checklist must force, because both are invisible until looked
for:

1. **The surface in the other rig.** Switch to caelestia and open it. The
   point of taking form and not colour is that it looks native there too; if it
   does not, this spec chose wrong.
2. **No nerd font.** Start the surface with a font-less environment
   (`QT_FONTPATH` pointed somewhere empty, or the family list filtered) and
   confirm the entries lose their icons and keep their layout, rather than
   showing boxes.

## Out of scope

- Part B: the drawn keyboard as the binds pane's primary view, the
  ANSI/ISO/TKL/60% picker, the region for keys no physical layout carries
  (`XF86*`, mouse buttons, arrows — 22 of serpantinum's 62 bound keys and 12 of
  caelestia's 52 cannot be drawn on the keyboard as it stands), and the
  click-inspect-move gesture.
- DPI scaling.
- The switcher surface. It already has its own handwriting; nothing here
  changes it.
