# Rigger

Switch your whole Hyprland desktop — config, keybinds, theme, shell — with one
keypress, without logging out.

A **rig** is one such desktop: someone's dotfiles, a ricing project, your own
setup. Rigger doesn't contain any: you point it at folders you already have, and
it switches between them.

```
SUPER + SHIFT + D     the switcher
SUPER + SHIFT + B     every rig's keybinds, side by side
```

## How it works

You list your rigs:

```
# ~/.config/rigger/rigs.conf
rigs = ~/dotfiles/rigs
```

That's the whole setup. Rigger looks inside each folder, finds the Hyprland
config wherever it lives (`hypr/`, `.config/hypr/`, `dots/.config/hypr/`), and
takes the directories next to it — `kitty`, `fish`, `gtk-3.0`, whatever is there
— as what that rig hands over to `~/.config` while it's active.

Nothing is written into a rig, and nothing is deleted. What was in `~/.config`
before rigger moves to `<name>.pre-rig` and comes back when a rig doesn't take
that place.

A switch is: check that every place is free → move the symlinks → tell Hyprland
to re-read its config → reconcile the running daemons. Hyprland loads rigger's
entry point, which loads the new rig — so binds, settings, window rules and the
shell all change at once, and nothing from the old rig is left behind.

## Install

Needs Arch with Hyprland on the lua config provider, plus `quickshell`, `lua`,
`systemd`, `libnotify`, and for the settings window `python-gobject`, `gtk4`,
`libadwaita`. Optional: `grim`, `fuzzel`.

```bash
sudo pacman -S quickshell lua libnotify python-gobject gtk4 libadwaita
```

```bash
git clone https://github.com/shalyn42k/rigger ~/Dev/rigger
~/Dev/rigger/bin/rigger install     # creates ~/.config/rigger/rigs.conf
$EDITOR ~/.config/rigger/rigs.conf  # list your rigs
~/Dev/rigger/bin/rigger install     # finish
```

Then log out and back in — Hyprland reads the entry point at startup.

`rigger uninstall` takes everything back and returns your original `~/.config`.

## Commands

```
rigger switch <name>    switch to a rig
rigger menu             the switcher overlay
rigger settings         the settings window: every rig's binds, in words
rigger status           the active rig and where the links point
rigger doctor           what rigger sees in each rig, and what's wrong
rigger uninstall        take it all back
```

## The keybind contract

Optional, and empty by default. Declare an action once:

```
# ~/.config/rigger/contract.conf
launcher = SHIFT + TAB
```

…and drop an executable named `launcher` into `<rig>/actions/` in every rig that
has one. The same key then opens each rig's own launcher, because the rig is
picked at the moment of the press. `rigger settings` shows every rig's binds side
by side, so you can see where two rigs disagree.

## Theming

Switching a rig swaps its config files, but a program that reads its config once —
at startup — keeps the previous look until something tells it otherwise. Rigger
handles that in three layers, and only the middle one is its own business.

**The rig paints what it ships.** If a rig has `theme/apply` (executable), rigger
runs it on every switch and at login. That is where a rig regenerates its colors
from its wallpaper and writes them wherever they belong:

```bash
#!/usr/bin/env bash
# <rig>/theme/apply
here="$(dirname "$(readlink -f "$0")")"
wallpaper="$("$here/wallpaper")"
[ -f "$wallpaper" ] && matugen --config "$here/../matugen/config.toml" image "$wallpaper"
```

The knowledge lives with the rig, so anyone who takes that rig gets its theming
too. For a rig you don't own, the same file can go in
`~/.config/rigger/rigs/<name>/theme/apply` — rigger looks there first, and the rig
stays untouched.

**Rigger refreshes what is standard.** After that step it re-parses the GTK
cascade (so running GTK apps pick up the new theme) and signals kitty to re-read
its config. Both are skipped when the tool isn't there. Apps that watch their own
files — Vesktop, Obsidian and friends — need nothing.

**Your hook does the rest.** `~/.config/rigger/hooks/post-switch <name> <path>`
runs after every switch, for anything that belongs to you rather than to a rig.

Qt applications don't re-read their theme while running; those change on restart.

## Where it is

Working, on its author's machine, with two rigs. The pieces below are done:

- the registry and rig discovery, wherever the config lives inside a folder;
- linking into `~/.config` with backups, a manifest and a refusal to overwrite;
- the entry point: it loads the active rig and owns the switcher bind, so a
  broken rig can't lock you out;
- the switch pipeline with its stages, and the overlay that animates them;
- autostart interception and daemon reconciliation through systemd scopes;
- the cross-rig keybinds reference.

Not there yet:

- the frozen frame: while a rig's shell comes up you watch it assemble itself,
  instead of a still screenshot covering the gap;
- rigs on the older `hyprland.conf` format — lua only for now;
- an AUR package;
- configurable binds for the switcher and the reference;
- editing a rig's own keybinds from the settings surface;
- a settings surface beyond the keybinds reference.

Design notes live in `docs/design/`; `docs/tech-debt.md` is the list of
what's known to be rough.
