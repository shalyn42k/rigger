# Rigger

Switch your whole Hyprland desktop (config, keybinds, theme, shell) with one
keypress, without logging out. See and change every rig's keybinds in one window.

![Rigger's settings window with the keyboard map open](preview.png)

A **rig** is one complete desktop: someone's dotfiles, a ricing project, or your
own setup. Rigger doesn't ship any rigs. You point it at folders you already
have, and it switches between them. Nothing inside a rig is ever modified.

## Install

You need Arch Linux and Hyprland with the lua config. Rigs written in the older
`hyprland.conf` format aren't supported yet.

```bash
curl -fsSL https://raw.githubusercontent.com/shalyn42k/rigger/main/install.sh | bash
```

The installer installs the missing packages (it asks first), adds the `rigger`
command, and asks where your rigs are: one rig's folder, or a folder that holds
several. Rigger finds each rig's Hyprland config by itself, up to three folders
deep. Then log out and back in.

**To update**, run the same command again. It shows what changed, and it
won't touch the code if you edited it.

To add rigs later, use the folder button in the settings window, or list them
in `~/.config/rigger/rigs.conf`:

```
rigs = ~/dotfiles/rigs              # every rig inside this folder
Work = ~/src/work-dotfiles          # or a single rig, under a name you choose
```

To undo everything, run `rigger uninstall`. It restores your original
`~/.config`.

## Use

| Keys | What it does |
| :--- | :--- |
| `SUPER + SHIFT + D` | Open the switcher: pick a rig and press Enter |
| `SUPER + SHIFT + B` | Open the settings window (press again to close it) |

![The switcher](docs/screenshots/switcher.png)

**Switching** takes a few seconds. The old desktop stays on screen as a still
image until the new rig is ready, so you never watch it half-built.

![The settings window](docs/screenshots/settings.png)

**The settings window** lists every key combo in every rig, in plain words:

- **Search and filter.** Type to search by what a bind does or by its keys,
  for example `super+q`. The two menus at the top filter by rig and by category.
- **Change a bind.** Double-click a row to move the bind to another key, remove
  it, or put it back. The rig's own files are never edited.
- **Keyboard button (⌨).** Shows which keys are free and which are taken, for
  the modifiers you select.
- **Folder button.** Add a rig by picking its folder, rename it, or switch to it.
- **Health button.** Shows whether anything is wrong with your setup. It turns
  into a warning sign when something needs attention.

The window follows your GTK theme.

## Your monitors

A rig usually sets every monitor to `preferred` and lets Hyprland place it,
which is rarely what your desk looks like. Settings that belong to your machine
and not to any rig (resolution, refresh rate, position, scale, VRR) go into
`~/.config/hypr-local/hyprland.lua`:

```lua
hl.monitor({ output = "eDP-1",    mode = "1920x1080@144", position = "0x360",  scale = 1 })
hl.monitor({ output = "HDMI-A-1", mode = "2560x1440@144", position = "1920x0", scale = 1 })
```

Rigger loads this file after the active rig, on every rig and every switch, so
your settings win. The file is optional. If it has an error, you get a
notification, and the rig and rigger's own keys keep working.

## Commands

```
rigger switch <name>    switch to a rig
rigger status           show the active rig
rigger rigs add <path>  add a rig
rigger doctor           check what's wrong, if anything
rigger uninstall        undo everything
```

## License

[MIT](LICENSE).

---

P.S. The settings window, its keyboard map in particular, was inspired by
[hyprKCS](https://github.com/kosa12/hyprKCS), a keybind manager for Hyprland.
LLMs were used while developing this project.
