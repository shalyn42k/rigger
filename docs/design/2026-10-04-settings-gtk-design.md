# Design: the settings window becomes a GTK4 app

Date: 2026-10-04
Status: implemented 2026-10-04 (steps 1–4). Not done: `rigger doctor` does not report the settings window's dependencies — `rigger install` and `rigger settings` say it instead.

## Why

What the user said, in their words translated:

- The binds window is unreadable: "you can't tell what a bind is or what it
  does". Rows show raw dispatchers — `exec_cmd(/home/…/specialcycle…)` — and
  every rig's version of a combo at once.
- They want it to look and behave like hyprKCS
  (https://github.com/kosa12/hyprKCS): a quiet window, a toolbar on top, a
  plain table underneath, and the drawn keyboard behind a button rather than
  in the way. "Take its look and add our functions."
- They want it to follow GTK themes "like other apps".
- Installing rigger has to stay simple.

Decided in conversation:

- Settings is rewritten in **Python + GTK4 + libadwaita**, as an ordinary
  window, not a Quickshell overlay. Python rather than Rust (what hyprKCS
  uses) so there is nothing to compile.
- **The switcher (`SUPER + SHIFT + D`) stays on Quickshell.** Its frozen-frame
  transition needs a full-screen layer surface, which GTK does not give.
  So the switcher wears the rig's colours and settings wears the GTK theme.
  That split is accepted.

Not a reason, but worth knowing: hyprKCS's window in the user's screenshot is
empty because hyprKCS only parses `hyprland.conf` and these rigs are lua. An
empty table is not part of the look being copied.

## What stays

Everything below the window. The QML surface never parsed lua or walked rigs
itself; it ran commands and read JSON. The new window runs the same commands:

| need | command | output |
| :--- | :--- | :--- |
| rig names | `rig-active --list` | one per line |
| active rig | `rig-active` | name |
| a rig's binds | `rigbinds-dump <rig>` | JSON `{rig, binds[], remaps[], remapError, partial}` |
| move / remove a rig key | `kbm remap <rig> <from> <to\|->` | text, warnings on stderr |
| undo a move | `kbm unremap <rig> <from>` | text |
| rebind a contract action | `kbm set <action> <combo>` | text |
| apply | `kbm reload` (rig keys) / `kbm apply` (contract) | text |
| registry | `rigger rigs list\|add\|rename\|exclude\|include` | JSON / text |
| health | `rigger doctor --json` | JSON |
| switch | `rigger switch <name>` | stage lines |

No library, command or file format changes for this work. If the window needs
something these do not give, that is a separate change to the command, made
first, with its own test.

## The window

```
┌───────────────────────────────────────────────────────────────────────────┐
│ [All rigs ▾] [All ▾] [🔍 Search binds…          ]  [⌨] [▤ rigs] [♥ health] ✕│
├───────────────────────────────────────────────────────────────────────────┤
│ Modifiers      Key      Does                         Rigs                 │
│ SUPER          Q        Close window                 both                 │
│ SUPER + CTRL   Left     Move window left             both                 │
│ ALT + SHIFT    R        Run: caelestia record -s     caelestia            │
│ CTRL           J        Run: specialcycle            differs ≠            │
│ …                                                                         │
└───────────────────────────────────────────────────────────────────────────┘
```

`Adw.ApplicationWindow` with an `Adw.HeaderBar` holding the toolbar, over a
`Gtk.ColumnView`. Opened by `rigger settings` (`SUPER + SHIFT + B`), which keeps
its toggle: pressing the bind again closes it.

**Floating, centred.** A Hyprland window rule for the app id
`dev.rigger.Settings`, added to rigger's own `entry.lua`, makes it float at a
fixed size and centre. Without it the window tiles, which is not how a settings
window should arrive.

### Toolbar

- **Rig filter** — `All rigs` or one rig. Defaults to `All rigs`.
- **Category filter** — `All`, `Windows`, `Focus`, `Workspaces`, `Apps & scripts`,
  `Mouse`, `Other`. Categories come from the dispatcher (see *Readable rows*).
- **Search** — matches modifiers, key, the readable text and the raw command.
  Focused on open; typing goes straight into it.
- **Keyboard** — opens the keyboard map (below).
- **Rigs** — opens the rigs page.
- **Health** — opens the health page; carries a dot when doctor found problems.

Not copied from hyprKCS: *add keybind*, *bulk replace*, *save*. Rigger does
not write into rigs, and every edit here is applied the moment it is made, so
there is nothing to save. A new bind is a contract action, which is a
different feature.

### Readable rows

One row per combo. Columns:

- **Modifiers** and **Key** — the combo split, so the table sorts by key.
- **Does** — a sentence, not a dispatcher. Built by a small lookup in
  `humanize.py`:
  - `focus({direction=left})` → *Focus window left*
  - `window.move({direction=l})` → *Move window left*
  - `window.resize(...)` → *Resize window*; `window.drag()` → *Drag window*
  - `window.close()`, `window.float()`, `window.fullscreen()`, `window.pin()`
    → *Close window*, *Toggle floating*, *Toggle fullscreen*, *Pin window*
  - `workspace…` → *Go to workspace N*, *Move window to workspace N*,
    *Toggle special workspace*
  - `exec_cmd(<cmd>)` → *Run: <cmd>*, with any absolute path cut to its last
    component, so `/home/…/scripts/specialcycle.sh next` reads
    *Run: specialcycle.sh next*
  - a contract bind → its action name: *launcher*
  - anything not in the table → the dispatcher as written. Unknown is shown,
    never hidden.
- **Rigs** — with `All rigs`: *both* / *all*, the rig name when only one has
  it, or *differs ≠* when rigs do different things on it. With one rig
  selected this column is hidden and only that rig's binds are listed.

The raw command is the row's tooltip, so nothing is lost.

### Editing a bind

Activating a row (double-click or Enter) opens an `Adw.Dialog`:

- what the combo does in each rig, readable line above raw line;
- for the rig being edited: **Move to another key** (opens the keyboard in
  pick mode), **Remove**, and **Undo move** when the key was moved;
- for a contract action: **Change key** (also the keyboard in pick mode).

Which rig an edit applies to: the rig filter's rig, or the active rig under
`All rigs`. The dialog names it in its title — the same combo means different
things in different rigs, so an edit always says where it lands.

After a write the window runs the apply command and reloads the binds. A
refusal or a warning from `kbm` (for example "the contract already holds this
combo") is shown as an `Adw.Toast` with the command's own text. Nothing is
swallowed.

### The keyboard map

A separate `Adw.Window`, as in hyprKCS's *Visual Keyboard Map*:

- modifier toggles (`SUPER`, `SHIFT`, `CTRL`, `ALT`) and a rig dropdown;
- an ANSI layout drawn with `Gtk.Button`s; for the selected modifiers each key
  is **free**, **taken**, or **taken differently across rigs**, in three
  distinct styles;
- hovering a taken key shows what it does;
- **Density map** toggle: each key shaded by how many modifier combinations
  use it.

In pick mode (opened from *Move* / *Change key*) clicking a free key performs
the edit; clicking a taken one asks first, naming what would be overridden.

### Rigs and Health

Two `Adw.Dialog`s opened from the toolbar. They carry over what the QML panes
do today:

- **Rigs**: the list from `rigger rigs list`; *Add rig* opens a folder picker
  (`Gtk.FileDialog.select_folder`) and runs `rigger rigs add <path>`. Choosing a
  folder is the whole act of adding a rig. Rename, exclude/include, switch.
- **Health**: `rigger doctor --json` findings, grouped by rig.

## Theming

Nothing to build: libadwaita draws with the GTK theme and follows the system
light/dark preference. Rigs already hand over `gtk-4.0` to `~/.config` (see
`rigger rigs list`: `links` includes `gtk-4.0`), so a rig's own GTK styling
reaches this window on its own, the same way it reaches any other app.

## Code layout

```
src/settings/
  rigger_settings/
    __main__.py     entry: Adw.Application, app id dev.rigger.Settings
    commands.py     runs the commands above asynchronously (Gio.Subprocess)
    model.py        rig dumps -> rows; filters; pure, no GTK
    humanize.py     dispatcher -> sentence and category; pure, no GTK
    window.py       header bar, filters, column view
    bind_dialog.py  the edit dialog
    keyboard.py     the keyboard map, browse and pick
    rigs_dialog.py
    health_dialog.py
bin/rigger          cmd_settings starts it with python3 -m
tests/settings_test.sh   runs python3 -m unittest over model and humanize
```

`model.py` and `humanize.py` import nothing from GTK, so they are tested
without a display. Commands are never run on the main thread — a slow
`rigbinds-dump` must not freeze the window.

## Errors

- A command that fails or prints something that is not JSON: the window shows
  an `Adw.StatusPage` naming the command and its stderr instead of an empty
  table. An empty table means "no binds", nothing else.
- A rig whose dump is `partial` or has a `remapError`: a banner above the table
  naming the rig, as the QML pane does today.
- Missing `python-gobject`, `gtk4` or `libadwaita`: `rigger settings` says which
  one and how to install it, instead of a Python traceback.

## Install

`rigger install` checks for `python-gobject`, `gtk4`, `libadwaita` alongside
the tools it already checks, and `rigger doctor` reports them. On Arch that is
one `pacman -S` line, which the README gets.

## Testing

- Unit: `humanize` (every dispatcher in both of the author's rigs maps to a
  sentence or falls back to itself; paths are cut), `model` (rows, the
  *differs* mark, filters, search).
- Manual checklist, as for the earlier surfaces: open/close toggle, search,
  each filter, edit → toast → table updates, keyboard map free/taken, pick
  mode, add rig via folder picker, light and dark theme.

## Order of work

Each step is usable on its own and gets its own plan:

1. Window, toolbar, readable table, search, filters, edit dialog with
   *Remove* / *Undo move* / errors. `rigger settings` opens the new window.
2. Keyboard map: browse, density, pick mode → *Move* / *Change key*.
3. Rigs and Health dialogs.
4. Delete `src/kbm/` (the QML surface), keeping `src/shared/` for the
   switcher; README and `docs/tech-debt.md` updated.

Until step 4 the old QML window stays in the repo, unused, so step 1 can be
compared against it.

## Out of scope

- Adding new binds or contract actions from the window.
- ISO/JIS layouts on the keyboard map — ANSI only, as today.
- Changing the switcher's look.
- Per-rig GTK theme switching beyond what `gtk-4.0` links already do.
