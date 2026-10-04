# Rigger

Switch your whole Hyprland desktop (config, keybinds, theme, shell) with one
keypress, without logging out. Then see and change every rig's keybinds in one
window.

![Rigger's settings window with the keyboard map open](preview.png)

A **rig** is one such desktop: someone's dotfiles, a ricing project, your own
setup. Rigger doesn't contain any rigs. You point it at folders you already have,
and it switches between them.

```
SUPER + SHIFT + D     switch rig
SUPER + SHIFT + B     settings: every rig's keybinds, the rigs, their health
```

## Switching

![The switcher](docs/screenshots/switcher.png)

`SUPER + SHIFT + D` opens the switcher. Pick a rig and the desktop you are
leaving freezes into a photograph, which is swept away stage by stage as the
switch really happens:

1. check that every place in `~/.config` is free,
2. move the symlinks,
3. have Hyprland re-read its config,
4. reconcile the running daemons.

The overlay stays in front until the new rig's shell has stopped putting up
layers, so you don't watch the new desktop being built. If a shell never
settles, the overlay leaves after 5 seconds.

Hyprland loads rigger's entry point, and the entry point loads the active rig.
So binds, settings, window rules and the shell all change at once, and nothing
from the old rig is left behind. The switcher bind lives in rigger's own code,
not in a rig, so a broken rig can't lock you out of switching back.

## The settings window

`SUPER + SHIFT + B` opens a GTK4 / libadwaita window. It uses your GTK theme, light
or dark, like any other app.

![Every rig's binds, in words](docs/screenshots/settings.png)

**Every bind in words.** One row per key combo, in every rig:
`Move window left`, `Go to workspace 3`, `Run: caelestia record -s`, instead of
`window.move({direction=l})`. The *Rigs* column says whether a combo does the
same thing in every rig (`both`), something different (`differs ≠`), or exists
in only one rig.

- Filter by rig and by category (windows, focus, workspaces, apps & scripts, mouse).
- Search by what a bind does, by its command, or by its combo. You can type
  `super+q` the way you press it.
- Start typing anywhere and it goes into the search field. Esc clears the
  search, and a second Esc closes the window.

![A bind, in every rig](docs/screenshots/bind.png)

**Change a key.** Double-click a row, or select it and press Enter, to see what
the combo does in each rig and what you can do with it:

- **Move…**: give a rig's own bind another key.
- **Remove**: the key stops doing anything in that rig.
- **Put it back**: undo a move or a removal.
- **Change key…**: for a contract action (see below). It moves the action in
  every rig at once.

Rigger never edits a rig to do this. A rig's moved keys live in
`~/.config/rigger/rigs/<rig>/binds` and are applied while the rig's config is
read:

```
# <combo the rig binds> = <where you want it>, or - to remove it
ALT + Q = ALT + SHIFT + Q
SUPER + T = -
```

![The keyboard map](docs/screenshots/keyboard.png)

**The keyboard map.** The keyboard button draws an ANSI keyboard for the
modifiers you toggle:

- the same thing in every rig,
- different per rig, or bound in only some rigs,
- free.

Hover a key to see what it does, and click a taken key to open its bind. Choose
one rig to see only its keys. **Density map** shades each key by how many
modifier combinations use it.

![Picking a new key](docs/screenshots/pick.png)

Moving a bind opens the same keyboard in pick mode. A free key moves the bind
straight away. A taken key asks first, because both binds would fire.

![The rigs](docs/screenshots/rigs.png)

**Rigs.** *Add rig…* opens a folder picker, and choosing the folder is all it
takes to add a rig. You can also:

- rename a rig;
- choose which of its directories it hands over to `~/.config`;
- switch to it.

![Health](docs/screenshots/health.png)

**Health.** What `rigger doctor` found: whether rigger's entry point is in
place, each rig's config and links, files a rig left behind, and the last thing
rigger failed at. The toolbar button turns into a warning when something needs
attention.

## How rigs are found

You list your rigs, either from the settings window or by hand:

```
# ~/.config/rigger/rigs.conf
rigs = ~/dotfiles/rigs              # every rig in this folder
Work rig = ~/src/work-dotfiles      # or one rig, under a name you choose
```

Rigger looks inside each folder and finds the Hyprland config wherever it lives
(`hypr/`, `.config/hypr/`, `dots/.config/hypr/`, up to three levels down). The
directories next to it (`kitty`, `fish`, `gtk-4.0`, whatever is there) are what
that rig hands over to `~/.config` while it's active.

Nothing is written into a rig, and nothing is deleted. Whatever was in
`~/.config` before rigger moves to `<name>.pre-rig`, and comes back when the new
rig doesn't take that place.

## Install

You need Arch with Hyprland on the lua config provider, plus:

- `quickshell`, `lua`, `systemd` and `libnotify`;
- `python-gobject`, `gtk4` and `libadwaita` for the settings window.

`grim` and `fuzzel` are optional.

```bash
sudo pacman -S quickshell lua libnotify python-gobject gtk4 libadwaita grim
```

```bash
git clone https://github.com/shalyn42k/rigger ~/Dev/rigger
~/Dev/rigger/bin/rigger install     # creates ~/.config/rigger/rigs.conf
$EDITOR ~/.config/rigger/rigs.conf  # list your rigs
~/Dev/rigger/bin/rigger install     # finish
```

Then log out and back in, because Hyprland reads the entry point at startup.
After that you can add more rigs from the settings window.

`rigger uninstall` takes everything back and restores your original `~/.config`.

## Commands

```
rigger switch <name>      switch to a rig
rigger menu               the switcher overlay
rigger settings           the settings window (run it again to close it)
rigger status             the active rig and where the links point
rigger doctor [--json]    what rigger sees in each rig, and what's wrong
rigger rigs list          the registry; also add <path>, rename <old> <new>,
                          exclude|include <rig> <directory>
rigger uninstall          take it all back

kbm list [<rig>]          a rig's binds
kbm diff                  the combos where rigs disagree
kbm remap <rig> <from> <to|->    move or remove a rig's key
kbm unremap <rig> <from>  put it back
kbm set <action> <combo>  change a contract action's key
```

The settings window uses these same commands, so the terminal and the window
can't disagree about what a valid edit is.

## The keybind contract

The contract is optional, and empty by default. Declare an action once:

```
# ~/.config/rigger/contract.conf
launcher = SHIFT + TAB
```

…then put an executable named `launcher` into `<rig>/actions/` in every rig that
has one. The same key now opens each rig's own launcher, because the rig is
picked at the moment of the press. In the settings window a contract action
shows under its own name, and *Change key…* moves it in every rig at once.

## Theming

A switch swaps config files, but a program that reads its config only at
startup keeps the old look until something tells it otherwise. Rigger handles
that in three layers, and only the middle one is its own business.

**The rig paints what it ships.** If a rig has an executable `theme/apply`,
rigger runs it on every switch and at login. That is where a rig regenerates
its colors from its wallpaper and writes them wherever they belong:

```bash
#!/usr/bin/env bash
# <rig>/theme/apply
here="$(dirname "$(readlink -f "$0")")"
wallpaper="$("$here/wallpaper")"
[ -f "$wallpaper" ] && matugen --config "$here/../matugen/config.toml" image "$wallpaper"
```

The knowledge lives with the rig, so anyone who takes that rig gets its theming
too. For a rig you don't own, the same file can go in
`~/.config/rigger/rigs/<name>/theme/apply`. Rigger looks there first, and the rig
stays untouched.

**Rigger refreshes what is standard.** After `theme/apply`, rigger re-parses the
GTK settings so running GTK apps pick up the new theme, and signals kitty to
re-read its config. Each step is skipped when its tool isn't installed. Apps
that watch their own files, like Vesktop and Obsidian, need nothing. The
settings window is a GTK app, so a rig that hands over `gtk-4.0` restyles it too.

**Your hook does the rest.** `~/.config/rigger/hooks/post-switch <name> <path>`
runs after every switch, for anything that belongs to you rather than to a rig.

Qt applications don't re-read their theme while running, so they change on
restart.

## Where it is

It works on its author's machine, with two rigs. Done:

- the registry and rig discovery, wherever the config lives inside a folder;
- linking into `~/.config` with backups, a manifest, and a refusal to overwrite;
- the entry point, which loads the active rig and owns the switcher bind;
- the switch pipeline, with the frozen frame swept away by its real stages;
- autostart interception and daemon reconciliation through systemd scopes;
- the settings window: binds in words, the keyboard map, moving and removing a
  rig's keys, the contract, the rigs, and health.

Not there yet:

- rigs on the older `hyprland.conf` format (lua only for now);
- an AUR package;
- configurable binds for the switcher and the settings window;
- two binds a rig puts on the same combo show as one row;
- `rigger doctor` doesn't check the settings window's dependencies
  (`rigger install` and `rigger settings` do).

## Tests

```bash
bash tests/settings_test.sh       # the settings window's logic, no display needed
bash tests/kbm_contract_test.sh   # kbm writes the contract Hyprland reads
bash tests/doctor_test.sh
bash tests/rigreg_test.sh
bash tests/qml_lint.sh            # the switcher
```

Design notes live in `docs/design/`. `docs/tech-debt.md` lists what's
known to be rough.

## License

[MIT](LICENSE).

---

P.S. The settings window, its keyboard map in particular, was inspired by
[hyprKCS](https://github.com/kosa12/hyprKCS), a keybind manager for Hyprland.
LLMs were used while developing this project.
