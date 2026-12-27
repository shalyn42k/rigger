<p align="center"><img src="docs/assets/icon.svg" width="112" alt=""></p>
<h1 align="center">rigger</h1>

<!-- Checked against the code at 0.7.3. -->

<p align="center"><b>Switch your whole Hyprland desktop with one key.</b><br>Don't pick one. Keep them all.</p>

![Switching from caelestia to end-4 to serpantinum, with the same windows open](docs/assets/preview.webp)

A **rig** is one complete desktop: someone's dotfiles, a ricing project, or your
own setup. Rigger switches between the ones you have, without logging out.
It doesn't ship any rigs.

Stow and chezmoi put dotfiles in place. Rigger also swaps the running shell and the
keys, in [3 to 4 seconds on a laptop](docs/tested-on.md), and your windows stay open.

- **Everything changes together:** config, keybinds, theme and shell.
- **No blank screen in between.** A picture of the old desktop gives way to the new
  wallpaper, and your windows stay open. Not what the rig starts by itself, and maybe
  not what you open in the first seconds after a switch ([details](docs/commands.md#keys)).
- **All keys in one window.** Search, move or remove a bind of any rig.
- **Your rigs stay as they are.** Rigger never edits a file inside a rig.

## Showcase

| caelestia | end-4 | serpantinum |
| :---: | :---: | :---: |
| ![caelestia with its dashboard open](docs/assets/screenshots/desktop-caelestia.png) | ![end-4 with its side panel open](docs/assets/screenshots/desktop-end-4.png) | ![serpantinum with its music panel open](docs/assets/screenshots/desktop-serpantinum.png) |

| Every keybind of every rig | Which keys are free |
| :---: | :---: |
| ![The settings window with a search](docs/assets/screenshots/settings.png) | ![The keyboard map](docs/assets/screenshots/keyboard.png) |

## Install

You need Arch Linux and Hyprland with the lua config. The installer asks before it
installs packages, then asks for a **Folder**: answer `~/.config/hypr` for your own
config, or give a rig's folder. Press Enter alone when you have named them all.

**Your `~/.config` is not lost.** Rigger takes the place of `hypr`, and a rig that brings
`kitty` or `waybar` takes the place of those while it is on. Yours wait beside them as
`<name>.pre-rig`, and `rigger uninstall` puts them back.

```bash
curl -fsSL https://raw.githubusercontent.com/shalyn42k/rigger/main/install.sh | bash
```

Rigger starts at your next login: a first install, run in a terminal inside Hyprland,
offers to log you out at the end, if you named a rig. Then press `SUPER + SHIFT + D`. If `rigger` isn't found,
`~/.local/bin` isn't on your `PATH`: the installer shows the line to add. To update, run the
same command again.

**Which rigs work**

- `hyprland.lua`: yes.
- `hyprland.conf` only: no. Port it to lua; Hyprland 0.57 and later don't read it either.
- Both files in one rig: rigger uses the lua one.

> [!WARNING]
> Adding a rig runs its code, even before you switch to it: a lua config is a
> program, and rigger runs it to read its keys. Add only dotfiles you trust.

## Add your rigs

**Your own config, once.** It becomes the rig "my":

```bash
rigger rigs add ~/.config/hypr
```

Your `hypr` folder is copied. **From then on, edit the copy:**
`~/.local/share/rigger-rigs/my/hypr`. If `~/.config/hypr` is a link, nothing is
copied and you keep editing it where it is. If it leads into a rig you have already
added, rigger says so and adds nothing.

**Somebody else's rig.** Install its packages, but **don't let its own installer copy
configs while rigger is on**: it would write over rigger's files
([why, and what to run instead](docs/rigs.md#a-rigs-own-installer)). Put your rig's link
and name in place of `<link to the rig's repository>` and `rig-name`:

```bash
# download it, with the parts it keeps in other repositories
git clone --recurse-submodules "<link to the rig's repository>" ~/rigs/rig-name
cd ~/rigs/rig-name
# now install its packages, the way its README says; rigger doesn't do that

# put it on the list; its files stay as they are
rigger rigs add ~/rigs/rig-name
# see which of the programs it starts you don't have
rigger check rig-name
```

For example, end-4: the link is `https://github.com/end-4/dots-hyprland`, the name `end-4`,
the packages alone are `./setup install-deps`. Then press `SUPER + SHIFT + D`.

If you gave the installer no rig, add one, then run `rigger install`, log out and back in.

To take a rig off the list: `rigger rigs remove rig-name`. Its folder stays.

## Your own keys and layout in every rig

Put them in `~/.config/hypr-local/hyprland.lua`. Rigger loads this file after
whichever rig is on:

```lua
-- two keyboard layouts, Alt + Shift switches between them
hl.config({ input = { kb_layout = "us,ua", kb_options = "grp:alt_shift_toggle" } })

-- a key of your own; unbind first, or the rig's action for it runs too
hl.unbind("SUPER + T")
hl.bind("SUPER + T", hl.dsp.exec_cmd("kitty"))
```

Save it and run `hyprctl reload`. [More about your own keys](docs/rigs.md#your-own-keys-in-every-rig)

## Use

| Key or command | What it does |
| :--- | :--- |
| `SUPER + SHIFT + D` | Pick a rig, press Enter |
| `SUPER + SHIFT + B` | Settings: keybinds, rigs, transitions, health |
| `rigger doctor` | Says what is wrong, if anything |
| `rigger uninstall` | Puts your own `~/.config/hypr` back, as it was before rigger |

**A rig came up empty?** `SUPER + SHIFT + D` still works, so you can go back.
Then run `rigger doctor`.

## Tested on

Hyprland 0.57.2 on Arch, December 2026. The list is from rigger 0.7.0; on 0.7.3 caelestia
and serpantinum were switched again.

- **Every day, on a laptop:** adapted versions of
  [caelestia](https://github.com/caelestia-dots/caelestia) and
  [serpantinum](https://github.com/ilyamiro/serpantinum), the ones in the pictures.
- **Switching there and back, in a virtual machine:** [end-4](https://github.com/end-4/dots-hyprland),
  [ML4W](https://github.com/mylinuxforwork/dotfiles) and
  [Tsugumori](https://github.com/Aleph1-9012/Tsugumori).
- **Doesn't come up without its own installer:**
  [HyDE](https://github.com/HyDE-Project/HyDE). After the installer it wasn't tested.
- **Not tested:** other distributions, older Hyprland, and machines with only
  AMD or Intel graphics. [Details](docs/tested-on.md)

## More

[Rigs in detail](docs/rigs.md) ·
[Transitions, colours, logos](docs/looks.md) ·
[Telling rigger what a rig needs](docs/requires.md) ·
[Keys, settings window, commands](docs/commands.md) ·
[Uninstalling](docs/uninstall.md) ·
[What each version brings](https://github.com/shalyn42k/rigger/releases)

Something broke? Open an [issue](https://github.com/shalyn42k/rigger/issues) with
the output of `rigger doctor`. Read it first: it shows your user name and paths, and
may quote a line of your config. [What else helps](docs/commands.md#reporting-a-problem)

## License

Copyright (C) 2026 shalyn42k. Rigger is under the [GPL-3.0](LICENSE); versions up to 0.7.2
came out under MIT and stay under it. The rigs in the pictures and their wallpapers stay under their own
licences: caelestia and end-4 GPL-3.0, serpantinum AGPL-3.0.

The settings window, its keyboard map in particular, was inspired by [hyprKCS](https://github.com/kosa12/hyprKCS).
LLMs were used while developing this project.
