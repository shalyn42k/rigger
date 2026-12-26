# Rigs in detail

<!-- Checked against the code at 0.7.1. -->

[Back to the README](../README.md)

## Installing and updating

The installer installs the missing packages (it asks first), adds the `rigger`
command, and asks where your rigs are: one rig's folder, or a folder that holds
several. Rigger finds each rig's Hyprland config by itself, up to three folders
deep. Then log out and back in. If `~/.local/bin` isn't on your `PATH`, the
installer shows the line that adds it for your shell; it doesn't write it.

**To update**, run the same command again. It shows what changed, and it
won't touch the code if you edited it. [CHANGELOG.md](../CHANGELOG.md) says what
each version brings.

## The list of rigs

To add rigs later, use the folder button in the settings window, or list them
in `~/.config/rigger/rigs.conf`:

```
rigs = ~/dotfiles/rigs              # every rig inside this folder
Work = ~/src/work-dotfiles          # or a single rig, under a name you choose (not "-...")
```

A `#` after a space in `rigs.conf` starts a comment.

## Your own config and a second one

The config you run now, `~/.config/hypr`, can't stay where it is as a rig:
rigger takes that folder over. So when you add it, rigger takes a copy and adds
that. Add your config first, then the other one:

```
rigger rigs add ~/.config/hypr      # your own config, as the rig "my"
rigger rigs add ~/rigs/other        # a second one
```

`~/.config/hypr` itself is only read. **From then on, edit your config in
`~/.local/share/rigger-rigs/my/hypr`**: that copy is what the rig runs. If
`~/.config/hypr` is a link (into your dotfiles, say), nothing is copied: the rig
links to the same folder, and you keep editing it there. If the name `my` is
taken, the rig is `my-2`.

Only the `hypr` folder is taken, not `kitty`, `waybar` and the other folders
next to it in `~/.config`. A link inside your config that leads nowhere stops
the copy; rigger names it.

Running the first command again answers with the rig you already have. If you
changed `~/.config/hypr` itself since, it makes a new copy and keeps the old one;
if it is a link, there is nothing to copy, and the rig stays the same while the
link points to the same folder.

## Somebody else's rig

Clone it, add its folder, look at what it lacks, switch:

```
git clone --recurse-submodules <its repository> ~/rigs/theirs
rigger rigs add ~/rigs/theirs
rigger check theirs                 # what it needs or starts and you don't have
rigger switch theirs
```

This needs a finished install. If you gave the installer no rig, add one, run
`rigger install`, and log out and back in first.

What a rig must have: a `hyprland.lua`, either right in its folder or in a `hypr`
folder at most three levels down (hidden folders other than `.config` are not
searched), and its programs, fonts and libraries on your system. Install those the
way its own README says; `rigger check` helps to find what is missing, but can't
know everything.

What rigger doesn't do: it doesn't install a rig's packages, run its installer or
change its files. A rig whose config only exists after its own installer has run
(HyDE is one) has to be installed that way first. Rigger switches the desktop of
your session, not the login screen, system services or your shell's settings.

[Tested on](tested-on.md) lists the rigs that were tried this way. Tsugumori locks
the screen when it starts: unlock it before you switch away.

If a rig comes up empty, its config probably failed while loading. `SUPER +
SHIFT + D` still opens the switcher, so you can go back, and `rigger doctor` says
what the error was.
