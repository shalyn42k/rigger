# Design: the two surfaces — the switcher and the settings

Date: 2026-09-12
Status: Binds/remap implemented;
the frozen frame and the Rigs/Health sections are still briefs.

Rigger has two quickshell surfaces. This is what they are today, what they are
meant to become, and the decisions already made about how — so the work can start
without re-deriving them.

## Where things are

| Piece | Path | How it runs |
| :--- | :--- | :--- |
| switcher | `src/switch/` | `rigger menu` → `qs -p <repo>/src/switch` |
| settings | `src/kbm/` | `rigger settings` → `qs -p <repo>/src/kbm` |
| shared QML tokens | `src/shared/` | imported by both |

Neither surface knows lua, rig layouts or file paths. Everything arrives as data
from commands:

| Data | Command | Shape |
| :--- | :--- | :--- |
| the rigs | `rigger scan` | `name<TAB>engine<TAB>wallpaper<TAB>role<TAB>logo` |
| rig names | `rig-active --list` | one per line |
| the active rig | `rig-active` | one name |
| a rig's binds | `rigbinds-dump <rig>` | JSON: `keys`, `dispatcher`, `owner`, `action`, `source`, plus `partial` |
| the contract | `kbm contract`, `kbm set`, `kbm apply` | text / writes |
| switch progress | `rigger switch <name>` on stdout | `stage <name> ok\|fail`, last line `active: <name>` |

Keep that boundary. A surface that starts parsing lua or guessing paths is a
surface that breaks the next time a rig is laid out differently.

## Surface 1 — the switcher

**Today.** A framed list of rigs (logo, name, active dot), Escape/arrows/Enter,
and a transition screen that animates the switch from the real stage lines the
pipeline prints: `preflight links settings animations rules reload daemons hooks`.

**What it should gain.**

1. **The frozen frame.** While the new rig's shell comes up, the desktop is
   visibly half-assembled — the old bar disappears, the wallpaper flickers, the
   new shell arrives in pieces. Cover it: before starting the switch, grab each
   output with `grim -o <output>` into `$XDG_RUNTIME_DIR/rigger/`, show it
   full-screen under the stage animation, and fade it out once the new shell's
   layers appear (the set of layer surfaces in `hyprctl layers -j`, ignoring the
   overlay's own namespace, stops changing for ~500 ms), with a ceiling of about
   5 s after the `daemons` stage. No `grim` — no frame, the switch is unchanged.
   The overlay is one window per monitor for this; it is a single window today.
2. **State a rig can be in.** A rig whose last load failed is worth marking:
   `~/.local/state/rigger/last-error` names it. Right now the only way to find out
   is a terminal.
3. **Search** once there are more than a handful of rigs — the surface already
   holds keyboard focus.

## Surface 2 — the settings

**Today.** One screen: every rig's binds side by side, a filter for the ones that
differ, search, and rebinding for contract actions through a drawn keyboard.

**What it should become** — three sections behind one window:

### Binds

What exists: contract actions, edited through `kbm set` + `kbm apply`.

What is missing, and is the biggest piece of this work: **rebinding a rig's own
keys**. The decision already taken, and the reasoning, because it is easy to get
wrong:

- **Never edit a rig's files.** A vendored shell keeps its defaults in a
  submodule that `rig-update` overwrites with `checkout --force`; combos are
  often computed (`vars.kbWindowFullscreen`, loops, functions), so rewriting the
  source is unreliable even when it is allowed; and a rig usually belongs to
  somebody else.
- **Remap at bind time instead.** The prelude (`.config/hypr-shared/rigbinds.lua`)
  already wraps `hl.bind` for every rig, before the rig's own config runs. A
  remap table read there can substitute the combo before the real bind happens —
  no rig file is touched, the change survives `rig-update`, and it works for
  binds written in any shape.
- **Where it lives.** `~/.config/rigger/rigs/<rig>/binds`, next to `exclude`, one
  line per change: `SUPER + F = SUPER + SHIFT + F`, and `SUPER + F = -` to drop
  the bind entirely. Next to `exclude` rather than in a store of its own, because
  everything rigger knows about a rig lives in one directory — which is also what
  makes a rename a single move.
- **When it applies.** At config load, so a switch (which is a reload) applies it.
  No relogin.
- **What can go wrong, and must be visible.** A remap keyed on a combo the rig no
  longer binds is orphaned — upstream moved its default, and the surface has to
  say so rather than silently doing nothing. A remap onto a combo that is already
  taken (by the rig or by the contract) is a conflict — warn before writing.
- **The reference must show the result.** `rigbinds-dump` reads a rig through the
  stub; it has to apply the same remap table, or the table on screen and the keys
  under your fingers disagree.

### Rigs

The registry is `~/.config/rigger/rigs.conf` and it is meant to be editable by
hand — the surface edits the same file rather than a second store:

- add a rig by path, with the registry's own validation (a folder is a rig when
  a Hyprland config is found in it, up to three levels down);
- rename — the name is also the key for `~/.config/rigger/rigs/<name>/`, so a
  rename has to move that directory with it;
- exclude a directory from what the rig hands over to `~/.config`
  (`~/.config/rigger/rigs/<name>/exclude`, one name per line);
- switch to a rig from here as well.

### Health

`rigger doctor` already answers this in a terminal: what rigger sees in each rig,
which directories it links, problems in the registry, whether `~/.config/hypr` is
rigger's, and stray files. Plus `last-error` from the last load. On screen it is
the difference between "my rig is broken" and "my rig is broken *because*".

### The surfaces' own keys

`SUPER + SHIFT + D` and `SUPER + SHIFT + B` are hard-coded in
`.config/hypr-shared/contract.lua` on purpose: they are the way out, and a file
that can be broken must not be able to take them away. Making them configurable
is fine — as a value read from the user's config with the current combo as the
fallback when the file is missing, unreadable or the value is empty.

## Rules the work has to keep

- **English** in every file, comment, message and commit; no attribution
  trailers.
- **Tests first**, with the existing harness (`tests/run.sh`, plain bash/lua, no
  frameworks). QML is linted by `tests/qml_overlay_test.sh`, which builds a module
  out of the sources so cross-component property errors are actually caught.
- **A test must not touch the machine it runs on.** Sandbox `HOME`,
  `XDG_CONFIG_HOME`, `XDG_STATE_HOME`; and if it starts systemd scopes, set
  `RIGGER_UNIT_PREFIX` — a test that stopped "the first rigger unit" once killed
  the author's running shell.
- **Nothing may cost the way out.** Whatever breaks, `SUPER + SHIFT + D` stays
  bound: the entry point loads every module of its own in `pcall` and binds the
  two surfaces by hand if the contract module fails. Keep that property.
- **Rigs stay untouched.** Everything rigger knows about a rig that the rig does
  not carry itself lives in `~/.config/rigger/rigs/<name>/`.
