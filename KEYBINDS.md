# Keybinds — the rigs' bind map

Reference for the hotkeys of both rig profiles: what works, where it works, and
which combos are free for your own binds.

> **Checked 2026-09-04.** caelestia was measured live (`hyprctl binds` → 99
> binds, 94 unique combos). serpantinum was derived from code — it can only be
> measured live from inside its own session. The derivation method was checked
> on caelestia: the list built from `keybinds.lua` + `variables.lua` + the
> contract matched the live measurement **exactly, 92 of 92** (the only
> differences are `Caps_Lock`/`Num_Lock` — the shell's indicator binds, not user
> binds).

> **Re-measured 2026-09-06.** `rigbinds-dump caelestia --verify` → **93 of 93**,
> the live measurement and the code derivation match exactly. Combos: caelestia
> 93, serpantinum 107, union 114 (it was 113: `SUPER+SHIFT+B` went to `kbm ui`).

> **Update 2026-09-06.** The switcher has been split from the personal
> dotfiles, and paths like `profiles/<rig>/…` no longer exist in this
> repository: only `rigs.conf` knows where a rig lives. Below, such a directory
> is written as `<rig>/` — resolve it through the registry
> (`~/dotfiles/profiles/<rig>` for the author). The layout is anchored on the
> `active` symlink from the same registry.

---

## 1. Where binds come from

| Rig | Load order |
| :--- | :--- |
| **caelestia** | 1) `.config/hypr-shared/rigbinds.lua` — ownership registry (first line)<br>2) `<caelestia>/hypr/hyprland/keybinds.lua` — the rig's set<br>3) `.config/hypr-shared/contract-binds.lua` — the contract, **last** |
| **serpantinum** | 1) `.config/hypr-shared/rigbinds.lua`<br>2) `<serpantinum>/shell/compositors/hyprland/config/keybinds.lua` — upstream defaults (submodule, **don't edit**)<br>3) `<serpantinum>/hypr/overrides.lua` — our binds on top of upstream<br>4) `.config/hypr-shared/contract-binds.lua` — the contract, **last** |

Two rules everything else follows from:

- **`hl.bind` adds, it doesn't replace.** Loading a set again doesn't give you
  the same list, it gives one twice as long (measured 2026-09-02: 99 → 187).
  That's why both `overrides.lua` and the contract remove a combo with
  `hl.unbind` before binding their own.
- **Whoever loads last wins.** The contract goes last on purpose: it holds
  `SUPER+SHIFT+D`, the switcher itself. If it went away together with the rig's
  set, a failed load of the new set would leave the system with no way to
  switch back.

**How one combo means different things in different rigs:** contract binds
call `~/.config/hypr-shared/bin/rigdo <action>`, which reads the `active`
symlink from the registry at the moment of the key press. So the contract
doesn't need rebinding on a switch — only the result changes.

---

## 2. The contract — works in both rigs

One combo, an action that "means the same thing", a separate implementation in
each rig.

The contract data is `.config/hypr-shared/contract.conf` (edited with
`kbm set`), and **the list below is secondary to it**. What a combo does is
decided by the rig through its own `actions/<action>` file: if the executable is
there, the rig supports it; if not, `rigdo` shows a notification.

Two combos are deliberately missing from the data and live in code
(`contract-binds.lua`): the switcher and the keybinds reference. A file that can
get broken shouldn't be able to take away the emergency exit.

| Combo | Action | caelestia | serpantinum |
| :--- | :--- | :--- | :--- |
| `SUPER+SHIFT+D` | **Rig switcher** (in code) | `dotprofile menu` | `dotprofile menu` |
| `SUPER+SHIFT+B` | **Keybinds reference** (in code) | `kbm ui` | `kbm ui` |
| `SHIFT+TAB` | Launcher | ✔ `actions/launcher` | ✔ `actions/launcher` |
| `SUPER+M` | Restart shell | ✔ `actions/shell` | ✔ `actions/shell` |
| `SUPER+F1` | Lock screen (`locked`) | ✔ `actions/lock` | ✔ `actions/lock` |
| `SUPER+SHIFT+S` | Screenshot | ✔ `actions/screenshot` | ✔ `actions/screenshot` |
| `SUPER+grave` | Clipboard | ✔ `actions/clipboard` | ✔ `actions/clipboard` |
| `SUPER+Y` | Wallpaper | twin → `SUPER+SHIFT+N` | ✔ `actions/wallpaper` |
| `SUPER+H` | Guide | twin → `SUPER+T` | ✔ `actions/guide` |
| `SUPER+ALT+M` | Music (widget) | twin → `SUPER+Z` | ✔ `actions/music` |
| `SUPER+N` | Network | — none | ✔ `actions/network` |
| `SUPER+ALT+S` | Calendar | — none | ✔ `actions/calendar` |
| `SUPER+SHIFT+O` | Settings | — none | ✔ `actions/settings` (same screen as the guide) |
| `SUPER+B` | Battery | — none | ✔ `actions/battery` → system panel |
| `SUPER+ALT+P` | Movies | — none | — none |

**Score:** of the 13 contract actions, 5 are implemented in caelestia and 12 in
serpantinum. `movies` isn't implemented anywhere — `SUPER+ALT+P` does nothing.

**Twin** — the rig has the action, but on its own combo rather than the
contract one; the rig declares this in a `twins` file (three lines in
caelestia, no file in serpantinum). `rigdo` then shows something like
"wallpaper" in rig "caelestia" is on SUPER + SHIFT + N. Where no twin is
declared and `actions/` is empty, the notification says the action doesn't
exist.

---

## A rig's own keys

A rig's binds are not edited where they are written. A vendored shell keeps its
defaults in a submodule that `rig-update` overwrites with `checkout --force`,
combos are often computed, and the rig usually belongs to somebody else. The
combo is substituted at bind time instead, by the prelude that already wraps
`hl.bind` for every rig.

The table is `~/.config/rigger/rigs/<rig>/binds`, one rule per line:

    SUPER + F = SUPER + SHIFT + F     move the bind
    SUPER + T = -                     remove it entirely

It applies at config load, so a switch applies it; `kbm reload` applies it
without switching. Nothing in the rig is touched, and the change survives
`rig-update`.

A rule whose combo the rig no longer binds is **orphaned** — upstream moved its
default. `kbm remap <rig>` marks those, and so does the settings surface: the
table saying a key moved while the key never did is the one failure that looks
like success.

**The final key's case is significant.** `normalize` deliberately preserves the
case of the last key in a combo so that `grave`, `Print` and `XF86AudioRaiseVolume`
survive intact. Only the modifiers are case-insensitive and get canonicalised.
So a rule written `super+f` normalizes to `SUPER + f`, which will never match a
rig binding `SUPER + F` — it silently does nothing, and shows up as **orphaned**
in `kbm remap <rig>` and in the settings surface. This is the designed feedback
path working, not a bug — but a reader who doesn't know the rule will lose ten
minutes to it.

---

## 3. Same in both rigs

These combos are bound in both rigs to the same action. Muscle memory carries
over between rigs without relearning — that was the whole point.

### 3.1 Windows

| Combo | Action |
| :--- | :--- |
| `SUPER+Q` | Close window |
| `SUPER+F` | Fullscreen |
| `SUPER+ALT+F` | Maximized (fullscreen with borders) |
| `SUPER+ALT+Space` | Toggle floating |
| `SUPER+SHIFT+F` | Toggle floating (F mnemonic) |
| `SUPER+P` | Pin |
| `SUPER+I/J/K/L` | Focus ↑/←/↓/→ |
| `SUPER+SHIFT+I/J/K/L` | Move window ↑/←/↓/→ |
| `SUPER+ALT+I/J/K/L` | Resize window (−10%/+10% of the current size) |
| `ALT+Q` | Group windows (tabs) |
| `ALT+TAB` | Next tab in the group |

### 3.2 Workspaces

| Combo | Action |
| :--- | :--- |
| `SUPER+A` / `SUPER+D` | Workspace −1 / +1 |
| `SUPER+scroll` | Workspace −1 / +1 |
| `SUPER+1..0` | Go to workspace N |
| `SUPER+SHIFT+1..0` | Move window to workspace N |
| `SUPER+S` | Scratchpad |
| `SUPER+Z` | Music — feishin |
| `SUPER+X` | Chat — vesktop |
| `SUPER+C` | Todo — obsidian |
| `SUPER+V` | Messenger — AyuGram |
| `SUPER+SHIFT+X` | Pull a window out of a special workspace onto the current one |
| `CTRL+J` / `CTRL+L` | Cycle special workspaces prev / next |

`SUPER+Z/X/C/V` mean "toggle if running, otherwise launch". caelestia matches
feishin and AyuGram by process name (`pgrep -x`) and the rest by window class;
serpantinum matches everything by class except AyuGram. The difference is
historical and doesn't affect behaviour.

`SUPER+1..0` are implemented differently: caelestia routes them through
`wsaction.fish` (needed for multi-monitor), serpantinum uses `hl.dsp.focus`
directly.

### 3.3 Apps

| Combo | App |
| :--- | :--- |
| `SUPER+TAB` | Terminal — kitty |
| `SUPER+W` | Browser — zen-browser |
| `SUPER+R` | Editor — codium |
| `SUPER+E` | Files — thunar |
| `SUPER+T` | Bind cheatsheet — hyprkcs |

All five go through `app2unit` into their own systemd scope and don't die with
the process that launched them.

In serpantinum, upstream used three of these for its own things (`SUPER+E` →
nautilus, `SUPER+R` → shell reload, `SUPER+W` → wallpaper toggle) — they've been
rebound to the shared meaning. The rig's features aren't lost: wallpaper is on
`SUPER+Y`, shell restart on `SUPER+M`.

### 3.4 Mouse

| Combo | Action |
| :--- | :--- |
| `SHIFT` + drag (btn 274) | Move window |
| `CTRL` + drag (btn 274) | Resize window |
| `SUPER+SHIFT` + btn 272 | Pull window to the current workspace |
| `SUPER+SHIFT` + btn 273 | Send to `special:secret` |

### 3.5 Power and gamemode

| Combo | Action |
| :--- | :--- |
| `SUPER+ALT+Escape` | Poweroff |
| `SUPER+G` | Gamemode submap — the same key enters and leaves |

Gamemode locks every bind in the session so a stray `SUPER+Q` doesn't close the
game window. Volume is redefined explicitly inside the submap: the submap
cancels **all** binds, XF86 ones included, and without that the volume keys
would be dead in games.

### 3.6 Hardware keys

The keys are the same, the tool behind them differs — because different shells
draw the OSD.

| Key | caelestia | serpantinum |
| :--- | :--- | :--- |
| `XF86AudioRaiseVolume` / `Lower` | `wpctl` (5% step) | `serpantinum volume raise/lower` |
| `XF86AudioMute` | `wpctl set-mute` | `serpantinum volume mute-toggle` |
| `XF86AudioMicMute` | `wpctl set-mute` (source) | `serpantinum volume mic-toggle` |
| `XF86MonBrightnessUp` / `Down` | global `caelestia:brightnessUp/Down` | `serpantinum brightness raise/lower` |

In caelestia, brightness goes through the shell's global rather than calling
`brightnessctl` directly: the direct call bypassed the shell's handler and no
OSD was drawn.

### 3.7 Keyboard layout

`SUPER+SPACE` toggles pl ↔ ru in **both** rigs. It's the xkb option
`grp:win_space_toggle` from each rig's `input.lua`, not a bind — **it doesn't
show up in `hyprctl binds`**. serpantinum upstream put `playerctl play-pause`
on the same combo and both fired: switching the language un-paused the player.
We remove it (`overrides.lua`); play-pause stays on `XF86AudioPlay/Pause`.

---

## 4. caelestia only

These need the `caelestia` shell; in serpantinum these combos are **free**.

| Combo | Action |
| :--- | :--- |
| `SUPER+O` | `caelestia resizer pip` — picture in picture |
| `SUPER+SHIFT+R` | `caelestia record` — screen recording |
| `ALT+SHIFT+R` | `caelestia record -s` — recording with sound |
| `SUPER+SHIFT+N` | `caelestia scheme set -r` — random color scheme |
| `SUPER+ALT+N` | Toggle dark / light theme |
| `CTRL+SHIFT+Escape` | `caelestia toggle sysmon` — system monitor |
| `SUPER+ALT+F12` | Test notification (dev) |

---

## 5. serpantinum only

Upstream defaults we left alone. In caelestia these combos are **free**.

| Combo | Action |
| :--- | :--- |
| `SUPER+←/→/↑/↓` | Focus (duplicate of `SUPER+IJKL`) |
| `SUPER+SHIFT+←/→/↑/↓` | Resize window by ±50 px |
| `SUPER+CTRL+←/→/↑/↓` | Move window |
| `SUPER+RETURN` | Terminal (duplicate of `SUPER+TAB`) |
| `ALT+F4` | Close window (duplicate of `SUPER+Q`) |
| `Print` | Region screenshot |
| `SHIFT+Print` | Region screenshot with editor |
| `SUPER+Print` | Full screen screenshot |
| `SUPER+SHIFT+Print` | Full screen with editor |
| `XF86PowerOff` | Lock screen |
| `XF86AudioPlay` / `XF86AudioPause` | `playerctl play-pause` |
| `SUPER` + drag btn 272 / 273 | Move / resize window |

Upstream's `SUPER+L` (lock screen) is overridden by our focus-right — the lock
screen lives on the contract's `SUPER+F1` and on `XF86PowerOff`.

---

## 6. Free combos

Computed by subtracting the union of both rigs (114 taken combos) from the grid
`SUPER` × {—, SHIFT, CTRL, ALT} × {A–Z, special keys}. To recount, run
`rigbinds-dump <rig>` for both rigs and take the union of their `keys`.

Since the previous count (2026-09-04, 113 combos) one more is taken:
**`SUPER+SHIFT+B` went to the keybinds reference** (`kbm ui`, §2) — it's no
longer in the free list.

### 6.1 Free in both rigs — take it and bind it

| Prefix | Letters | Special keys |
| :--- | :--- | :--- |
| `SUPER+` | **U** | `space`\*, `Escape`, `F2`–`F12` |
| `SUPER+SHIFT+` | A C E G H M P Q T U V W Y Z | `grave` `TAB` `RETURN` `space` `Escape` `F1`–`F12` |
| `SUPER+CTRL+` | **the whole A–Z grid** | `grave` `TAB` `RETURN` `space` `Escape` `Print` `F1`–`F12` |
| `SUPER+ALT+` | A B C D E G H O Q R T U V W X Y Z | `grave` `TAB` `RETURN` `Print` `←→↑↓` `F1`–`F11` |

\* `SUPER+space` is taken by the xkb layout switch (§3.7) — it's invisible in
`hyprctl binds`, but don't touch it.

**`SUPER+CTRL+` is the biggest reserve: it's entirely free.** The only
exception is the arrows, which serpantinum uses (§5).

**`SUPER+U`** is the only free bare `SUPER+<letter>`. It used to duplicate the
launcher and was freed up.

### 6.2 Free in only one rig

Fine for a rig-specific button, but not for the contract — "one key means
different things in different rigs" is exactly what the contract forbids.

- **Free in serpantinum:** `SUPER+O`, `SUPER+SHIFT+R`, `SUPER+SHIFT+N`,
  `SUPER+ALT+N`, `SUPER+ALT+F12`, `ALT+SHIFT+R`, `CTRL+SHIFT+Escape`
- **Free in caelestia:** `SUPER+RETURN`, `ALT+F4`, `Print` (all variants),
  `SUPER+←→↑↓`, `SUPER+SHIFT+←→↑↓`, `SUPER+CTRL+←→↑↓`, `XF86PowerOff`,
  `XF86AudioPlay/Pause`

### 6.3 Adding a bind

Cross-rig (must work in any rig) → a line in
`.config/hypr-shared/contract.conf` (or `kbm set <action> <combo>`), plus an
executable `actions/<action>` in EVERY rig that supports it. There's nothing to
edit in `bin/rigdo`: it doesn't know the list of actions, it looks for the file.
Rig-native → the rig's `keybinds.lua` (caelestia) or `overrides.lua`
(serpantinum, through `rebind`, not `hl.bind`).

serpantinum upstream (`<serpantinum>/shell/`) is a submodule and must not be
edited: `rig-update` does `checkout --force`. Everything on top of it goes into
`overrides.lua`, and changes to the upstream code itself go into
`<serpantinum>/patches/*.patch`, which `rig-update` re-applies after every pin
move.

---

## 7. Known issues

**`SUPER+B` in serpantinum — FIXED 2026-09-04.** Upstream bound it to
`msg toggle system` (the system panel, which also shows the battery), the
contract loaded last and overrode it with `rigdo battery`, and the hint pointed
back at itself — the panel was unreachable from the keyboard. Closed together
with the move to `actions/`: `<serpantinum>/actions/battery` does exactly
`msg toggle system`. Kept as a record of why hint messages in code turned out
to be a dead end.

**Binds don't switch on a hot switch.** `dotprofile switch` changes symlinks,
colors, WM settings, animations, window rules and the shell, but the `binds`
stage is deliberately disabled ([bin/dotprofile](bin/dotprofile), `cmd_switch`)
— tearing down a set through handles crashed the compositor (two SIGSEGVs on
2026-09-02, both in `CLuaKeybind::push`). As a result, until you relog, the
binds of **both** rigs sit on the combos at once. Measured 2026-09-04 in a
session where the `active` symlink already pointed at `serpantinum` while
`$XDG_STATE_HOME/rigswitch/last-lua` still said `caelestia`: 113 binds instead
of 99, including live `SUPER+O` (caelestia's PiP) and `CTRL+SHIFT+Escape`
(caelestia's sysmon).

Contract combos survive this — they go through `rigdo`, which reads the
`active` symlink at the moment of the key press, so they do the right thing
immediately. It's the rig-native ones that break: both binds fire on the same
combo.

The way to fix it is in `docs/tech-debt.md` #1: remove binds with
`hl.unbind(combo)` instead of handles, and test in a separate headless Hyprland
instance, not in the working session.

**lua require cache.** `hyprctl reload` may not pick up edits to `*.lua`
because of the module cache — some binds "don't work" until a full rig switch
(`dotprofile menu`) or a relogin.

---

## 8. Checks

`tests/rig_contract_parity_test.lua` keeps the sets from drifting apart
silently: it holds the `RIG_ONLY` list (§4 and §5) and fails if a rig-native
combo leaks into the contract or a contract combo gets lost.

```bash
tests/run.sh
```
