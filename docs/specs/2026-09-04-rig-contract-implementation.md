# The switcher as software: the rig contract

Date: 2026-09-04. Status: **implementation plan**. Replaces the idea in
`2026-09-03-rig-contract-idea.md` (deleted) — that one set the direction, this
one describes exactly what to do.

## Goal

The rig switcher is a standalone project, not part of these dotfiles. The user
gives it a rig directory and everything else just works: the switcher finds the
rig and knows how to start it and where to get its palette, wallpaper and logo.

There's a single definition of done: **the switcher contains no rig names.**
Adding a rig = dropping in a directory. Not a single line of code.

---

## 1. Where we are now (measured 2026-09-04)

| File | Mentions total | In code |
| :--- | ---: | ---: |
| `bin/rigdo` | 33 | **30** |
| `bin/kbd-theme-sync` | 18 | **16** |
| `bin/dotprofile` | 19 | 4 |
| `bin/rig-theme` | 15 | 4 |
| `.config/quickshell/rigswitch/Palettes.qml` | 8 | 4 |
| `.config/quickshell/rigswitch/scan-rigs.sh` | 5 | 4 |
| `.config/quickshell/rigswitch/RigIdentity.qml` | 4 | 2 |
| `bin/start-hyprland-profile` | 2 | 1 |
| **Total** | **126** | **65** |

The raw count (126) is inflated: in `dotprofile` and `rig-theme` almost
everything is comments recording measurements, and those don't need touching.
The work is concentrated in **two files: `rigdo` and `kbd-theme-sync` account
for 46 of the 65 mentions (71%)**.

No rig has the `actions/` and `theme/` directories the whole idea rests on. Some
of what's needed already exists: `scan-rigs.sh` finds rigs by globbing
`profiles/*/`, and rigs have `role` and `session.sh`.

---

## 2. What to build: a rig describes itself through its directory layout

No format and no parser — just a naming convention for files.

```
<rig directory>/
  role                    # a string: work | daily | …
  session.sh              # start|stop contract — required
  logo.svg                # logo for the switcher card
  animations-runtime.lua  # animations chunk for the hot switch
  hypr/                   # compositor config (as now)
  actions/                # one executable per contract action
    launcher              #   whatever is missing, the rig doesn't have
    lock
    …
  theme/
    palette               # executable: prints the NORMALIZED palette JSON
    wallpaper             # executable: prints the path to the current wallpaper
```

### 2.1 `actions/` — the 13 contract actions

The list comes from `KEYBINDS.md` §2. What each rig has today:

| Action | caelestia | serpantinum |
| :--- | :--- | :--- |
| `launcher` | `caelestia shell drawers toggle launcher` | `serpantinum msg toggle launcher` |
| `clipboard` | `pkill fuzzel \|\| caelestia clipboard` | `serpantinum msg toggle clipboard` |
| `screenshot` | global `caelestia:screenshotFreeze` | `serpantinum screenshot` |
| `lock` | global `caelestia:lock` | `serpantinum lock` |
| `shell` | `qs -c caelestia kill; qs -c caelestia -d` | `serpantinum reload` |
| `wallpaper` | — | `serpantinum msg toggle wallpaper` |
| `music` | — | `serpantinum msg toggle music` |
| `calendar` | — | `serpantinum msg toggle calendar` |
| `network` | — | `serpantinum msg toggle network` |
| `guide` | — | `serpantinum msg toggle guide` |
| `battery` | — | `serpantinum msg toggle system` ⚠ |
| `settings` | — | — |
| `movies` | — | — |

⚠ **`battery` in serpantinum is broken today, and this move fixes it.**
Upstream bound the system panel to `SUPER+B`; the contract loads last and
overrides the combo with `rigdo battery`, which shows the hint "battery lives in
the system panel (SUPER+B)" — pointing back at itself. The panel is unreachable
from the keyboard. An `actions/battery` file with `serpantinum msg toggle system`
closes that along the way.

`movies` is a stub in both rigs, i.e. `SUPER+ALT+P` does nothing anywhere. After
the move to "no file = no action" this becomes visible honestly, without a
special branch.

### 2.2 Differences from the 2026-09-03 idea, and why

Two places where the original idea doesn't survive contact with the code.

**`theme/wallpaper` is an executable, not a symlink.** The idea proposed a
symlink to the current wallpaper. That works for serpantinum: it keeps a
snapshot at a fixed path, `~/.cache/serpantinum/wallpaper/current_wallpaper.png`.
It doesn't work for caelestia: it stores not a file but **a path as text** in
`~/.local/state/caelestia/wallpaper/path.txt`, and the path changes with every
wallpaper change. A static symlink can't keep up, and keeping it current would
take yet another path unit. An executable that prints the path solves this
without moving parts and matches `actions/`.

**`theme/palette` prints normalized JSON, not an `accent-key`.** The idea
proposed a symlink to the rig's palette plus a line naming the accent key. One
key isn't enough: `Palettes.qml` uses **12 tokens** (`surface`,
`surfaceContainer`, `onSurface`, `primary`, `outline`, …), and the rigs name
them differently — caelestia has material-you names under `colours` without a
hash, serpantinum has catppuccin-like names with a hash. Today that's handled by
adapters inside `Palettes.qml`, and they'd stay there if the contract handed
over the raw file.

So normalization moves **into the rig**: `theme/palette` prints JSON with
exactly our 12 tokens and `#RRGGBB` values. Then the consumer is a single
`JSON.parse` without a single branch, and the knowledge of "where this rig keeps
its palette and what its keys are called" lives where it belongs: in the rig.

---

## 3. What to remove

| File | What goes away |
| :--- | :--- |
| `bin/rigdo` | The whole `case` of 13 branches × 2 rigs (67 lines → ~8). The script stops knowing rigs. |
| `bin/kbd-theme-sync` | Rig detection by `qs -c` / `quickshell -p`, the `CAELESTIA*`/`SERPANTINUM*` constants, the two branches for reading wallpaper and scheme |
| `Palettes.qml` | The entire `adapters` block (35 lines) — normalization moved into the rig |
| `scan-rigs.sh` | The `wallpaper_for()` function with a `case` on the rig name |
| `bin/rig-theme` | The `case` that picks the wallpaper path |
| `RigIdentity.qml` | The `caelestia: "grid", serpantinum: "serpentine"` table → read from the rig |
| `rigswitch/logos/` | The switcher's logo directory → `<rig>/logo.svg` |

`bin/dotprofile` **isn't rewritten**: its 4 code mentions are `|| echo caelestia`
fallbacks and default paths for the discord/obsidian themes. They can be removed
later; they don't affect the contract.

---

## 4. How to implement

One step at a time with a check after each — we're touching something that
works.

### Step 1. `actions/` in both rigs + a new `rigdo`

Lay out 5 files in `profiles/caelestia/actions/` and 11 in
`profiles/serpantinum/actions/` (table in §2.1), each `chmod +x`. Then
`bin/rigdo` becomes, in its entirety:

```bash
#!/usr/bin/env bash
# rigdo — runs an action of the active rig. Knows nothing about the rigs
# themselves: what a rig can do is defined by an executable in its actions/.
set -u
action="${1:-}"
[[ -n "$action" ]] || { echo "usage: rigdo <action>" >&2; exit 1; }

cmd="$HOME/rigger/profiles/active/actions/$action"
if [[ -x "$cmd" ]]; then
    exec "$cmd" "${@:2}"
fi
notify-send -u low "rigdo" "this rig has no \"$action\" action"
```

`profiles/active` is a symlink, so the rig is chosen at the moment of the key
press, exactly as now. That property must not be lost: it's what lets contract
combos survive a hot switch.

**Check:** go through all 13 contract combos in both rigs and compare with §2.1.
Separately, make sure `SUPER+B` in serpantinum opens the system panel.

### Step 2. `theme/` in both rigs

Four executables. `theme/wallpaper`:

```bash
# caelestia
cat "$HOME/.local/state/caelestia/wallpaper/path.txt" 2>/dev/null
# serpantinum
echo "$HOME/.cache/serpantinum/wallpaper/current_wallpaper.png"
```

`theme/palette` is a `jq` script that maps the rig's palette onto the 12 tokens.
The mappings are already written and tested — take them from `Palettes.qml`
(`adapters`, lines 51–86): caelestia maps keys one-to-one under `colours`, adding
the hash; serpantinum maps `base`→`surface`, `surface0`→`surfaceContainer`,
`mantle`→`surfaceContainerLow`, `text`→`onSurface`, `subtext0`→
`onSurfaceVariant`, `blue`→`primary`, `surface1`→`secondaryContainer`,
`subtext1`→`onSecondaryContainer`, `overlay0`→`outline`, `surface2`→
`outlineVariant`, `red`→`errorContainer`, `maroon`→`onErrorContainer`.

**Check:** `profiles/*/theme/palette | jq` gives 12 keys with `#RRGGBB` for both
rigs; `profiles/*/theme/wallpaper` prints an existing file.

### Step 3. Palette and wallpaper consumers

One at a time, with a check: `scan-rigs.sh` → `Palettes.qml` → `kbd-theme-sync`
→ `rig-theme`. Each replaces its branch on the rig name with a call to
`profiles/<rig>/theme/<what it needs>`.

`kbd-theme-sync` is the most visible: it also loses its active-rig detection
(instead of `pgrep` on the shell's command line, it reads the `profiles/active`
symlink, like `rigdo` does).

**Check:** switch rigs back and forth; the keyboard backlight follows the new
rig's wallpaper colors, and the overlay cards are drawn with their own rigs'
palettes.

### Step 4. Logos and identity

`rigswitch/logos/<rig>.svg` → `profiles/<rig>/logo.svg`. The animation style
from `RigIdentity.qml` moves into the rig — simplest as a line in the existing
`role` file or a separate `animation` file next to `logo.svg`. **Decide during
implementation**: `role` is already used by fastfetch, and a second value in it
might get in its way.

### Step 5. `dotprofile doctor` for the new contract

Check everything: whether `session.sh`, `role`, `logo.svg` exist, whether the
files in `actions/` are executable, whether `theme/palette` and `theme/wallpaper`
are broken, whether `theme/palette` outputs valid JSON with 12 keys.

### Step 6. Moving the switcher into its own repository

Only after steps 1–5 are done and no rig names remain in the switcher
(`grep -c 'caelestia\|serpantinum'` = 0 in executable lines).

---

## 5. What to decide before starting

- **Where rigs live once the switcher is a separate project.** Right now it's
  hard-coded as `~/rigger/profiles/*`. A list of paths in the user's config? A
  directory of symlinks? That determines what `scan-rigs.sh` reads.
- **Stay silent or show a hint** when a rig has no `actions/<action>`. A hint is
  proposed above (as now), but with 13 combos and a rig that supports 5, that's
  a lot of noise.
- **Compatibility:** move both rigs at once or keep a period where both schemes
  work. At once is simpler — there are only two rigs and both are ours.
- **Where the animation style goes** (step 4): a second field in `role` or a
  separate file.

---

## 6. Done when

1. `grep 'caelestia\|serpantinum'` over the executable lines of `bin/` and
   `.config/quickshell/` gives **0**.
2. A third rig is added by copying a directory and needs no code changes.
3. `tests/run.sh` — ALL PASS.
4. `dotprofile doctor` checks the whole contract.
