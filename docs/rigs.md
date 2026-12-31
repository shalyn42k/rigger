# Rigs in detail

<!-- Checked against the code at 0.7.5. -->

[Back to the README](../README.md)

## Installing and updating

The installer installs the missing packages (it asks first), adds the `rigger`
command, and asks where your rigs are: one rig's folder, or a folder that holds
several. Rigger finds each rig's Hyprland config by itself, up to three folders
deep. Then log out and back in. If `~/.local/bin` isn't on your `PATH`, the
installer shows the line that adds it for your shell; it doesn't write it.

**To update**, run the same command again. It shows what changed, and it
won't touch the code if you edited it. The
[releases page](https://github.com/shalyn42k/rigger/releases) says what each version brings.

## The list of rigs

To add rigs later, use the folder button in the settings window, or list them
in `~/.config/rigger/rigs.conf`:

```
rigs = ~/dotfiles/rigs              # every rig inside this folder
Work = ~/src/work-dotfiles          # or a single rig, under a name you choose (not "-...")
```

A rig that keeps its Hyprland config in an unusual place names it after `/./`:

```
Serp = ~/rigs/serp/./compositors/hyprland
```

On the left of `/./` is the rig's folder, on the right the folder in it that holds
`hyprland.lua`. If that folder goes away, rigger says so and doesn't pick another.
`rigger rigs add` writes such a line for you, see [below](#somebody-elses-rig).

A `#` after a space in `rigs.conf` starts a comment, and `~` is your home. `rigger
install` writes the file if there is none.

A config that is on the list already is not added twice, whichever folder or link
you reach it by: rigger names the rig it is. `rigger doctor` names a config that got
on the list twice by hand.

`rigger rigs remove <rig>` takes a rig off the list. It deletes nothing: it names the
rig's folder, and the settings rigger keeps for that rig, which count again if you
add it back. The rig that is on can't be removed; switch to another first. Neither
can a rig that a `rigs =` line brings in: move its folder out, or write a line for
each rig you keep.

## Your own config and a second one

The config you run now, `~/.config/hypr`, can't stay where it is as a rig:
rigger takes that folder over. So when you add it, rigger takes a copy and adds
that. Add your config first, then the other rigs.

`~/.config/hypr` itself is only read. **From then on, edit your config in
`~/.local/share/rigger-rigs/my/hypr`**: that copy is what the rig runs. If
`~/.config/hypr` is a link (into your dotfiles, say), nothing is copied: the rig
links to the same folder, and you keep editing it there. If the name `my` is
taken, the rig is `my-2`.

Only the `hypr` folder is taken, not `kitty`, `waybar` and the other folders
next to it in `~/.config`. They stay in place; while a rig that brings its own is on,
yours waits as `kitty.pre-rig` and comes back when you switch to one that doesn't. A link inside your config that leads nowhere stops
the copy; rigger names it.

Running the first command again answers with the rig you already have. If you
changed `~/.config/hypr` itself since, it makes a new copy and keeps the old one;
if it is a link, there is nothing to copy, and the rig stays the same while the
link points to the same folder.

## Somebody else's rig

The commands are in the [README](../README.md#add-your-rigs). They work as soon as the
`rigger` command is there. If you gave the installer no rig, add one, then run `rigger
install`, log out and back in.

What a rig must have: a `hyprland.lua`, either right in its folder or in a `hypr`
folder at most three levels down (hidden folders other than `.config` are not
searched), and its programs, fonts and libraries on your system. Install those the
way its own README says; `rigger check` helps to find what is missing, but can't
know everything.

**The config is somewhere else.** Then `rigger rigs add` adds nothing: it lists every
`hyprland.lua` it sees in the folder, each with the command that adds the rig with it.
Choose the one of the desktop: a lock screen or a login screen may have one too.

```bash
rigger rigs add ~/rigs/serp --config compositors/hyprland
```

A name can go after the folder. While such a rig is on, only its Hyprland config is linked into
`~/.config`, unless its folder is called `hypr`: then the folders beside it are linked too.

For example, [serpantinum](https://github.com/ilyamiro/serpantinum) on Arch, with the package
from its own repository instead of its installer:

```bash
git clone https://github.com/ilyamiro/serpantinum ~/rigs/serpantinum
(cd ~/rigs/serpantinum/packaging/aur/serpantinum && makepkg -si)
rigger rigs add ~/rigs/serpantinum --config compositors/hyprland
```

The package brings no wallpapers: choose a folder of yours in its settings.

**A folder you don't want in `~/.config`.** A rig hands over every folder beside its
config, and one may mean nothing there: `config`, for example. `rigger rigs exclude <rig>
config` keeps it out, from the next switch on.

After adding a rig, rigger says at once which of the things it needs you don't have.

What rigger doesn't do: it doesn't install a rig's packages, run its installer or
change its files. A rig whose config only exists after its own installer has run
(HyDE is one) has to be installed that way first. Rigger switches the desktop of
your session, not the login screen, system services or your shell's settings.

### A rig's own installer

Most installers copy their configs into `~/.config`. While rigger is on, the folders
there are links, and a copy goes through a link into the file behind it. The installer
of end-4, for one, writes its `hyprland.lua` over the file rigger starts from, and the
switcher goes with it. What it copies into other folders lands in the
rig that is on.

So run only the part that installs packages, if the installer has one
(`./setup install-deps` for end-4). If you need all of it, run `rigger uninstall`
first, then the installer, then `rigger install`. The installer then changes your own
`~/.config`, as it would without rigger, so keep a copy of what you care about.

If it has happened, this brings rigger's files back, for an install made with the
command from the README:

```
git -C ~/.local/share/rigger checkout -- .config/hypr-shared
hyprctl reload
```

[Tested on](tested-on.md) lists the rigs that were tried this way. Tsugumori locks
the screen when it starts: unlock it before you switch away.

If a rig comes up empty, its config probably failed while loading. `SUPER +
SHIFT + D` still opens the switcher, so you can go back, and `rigger doctor` says
what the error was.

## Your own keys in every rig

There are two ways, and they behave differently.

**`~/.config/hypr-local/hyprland.lua`** is this machine's own config: the keyboard
layout, monitors, keys that do the same thing everywhere. It is loaded after the rig,
so its settings win. A key the rig uses too has to be unbound first
(`hl.unbind("SUPER + T")`), or both actions run. An error in this file doesn't take
the rig or rigger's own keys away; `rigger doctor` shows it.

**`~/.config/rigger/contract.conf`** is for keys that mean the same thing in every rig
but are done by each in its own way, such as "open the launcher":

```
launcher = SHIFT + TAB
lock     = SUPER + F1 | locked
```

Each rig needs a script for each of these names, or the key does nothing there but
show a notification. **The key is taken from the rig all the same**, and from
`hypr-local` too. Rigger looks for the script in this order:

1. `~/.config/rigger/rigs/<rig>/actions/launcher`, yours, for a rig you don't own;
2. `actions/launcher` in the rig's folder.

It has to be executable (`chmod +x`). `rigger rigs add` and `rigger doctor` say when a
rig has no `actions` folder in either place. Without a `contract.conf` there are no
such keys, and nothing to do. If a line in it can't be read, none of these keys work and
`rigger doctor` shows the line; the switcher's and the settings window's keys stay.
