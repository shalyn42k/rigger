# Uninstalling

<!-- Checked against the code at 0.7.5. -->

[Back to the README](../README.md)

To uninstall, run `rigger uninstall`. It puts your own `~/.config/hypr` back
as it was before rigger first, in one step, so a running session loads it at
once, and then removes rigger's links. Files in `~/.config/hypr` that rigger
didn't make are not deleted: they move to `~/.config/hypr.leftover` (`-2` and
so on if that name is taken), and uninstall says so. If `~/.config/hypr` was a
link, the link comes back, and an older `hypr.pre-rig` stays where it was. If there was no
`~/.config/hypr` before rigger, such files stay where they are. If something is
in the way (a folder of yours where an old one has to return, or a new config
in `~/.config/hypr` while the old one still waits in `hypr.pre-rig`), it says
what is not done and exits with an error; put that right and run it again. A
run that was cut off is finished the same way.

Uninstall takes rigger's own files away too. A config that loads one of them
(`~/.config/hypr-shared/...`) stops at that line the next time Hyprland reads it, at
login at the latest: none of your keys after it, no shell. If the config that comes back
has such lines, uninstall names them before it changes anything and asks. Take the
lines out, or put them in `pcall`. `rigger uninstall --force` goes on without asking,
which is also the only way without a terminal.

If you are there already, this brings rigger's files back while its program is still on
the disk:

```
ln -sfn ~/.local/share/rigger/.config/hypr-shared ~/.config/hypr-shared
hyprctl reload
```

## What stops working

Some files are read only by rigger. Uninstall says so before it changes anything, leaves
them in place and names the ones you have:

- `~/.config/hypr-local/hyprland.lua`: this machine's monitors, keyboard layout and keys.
  Without it a monitor may go dark or change its refresh rate.
- `~/.config/rigger/contract.conf`: the keys shared by every rig.
- `binds` and `actions/` in `~/.config/rigger/rigs/<rig>/`: keys you changed in a rig and
  your own actions for it.

The keys in the last two work only through rigger: write the ones you need into your own
config.

To keep the first one, put this line at the end of your `~/.config/hypr/hyprland.lua`:

```lua
if not __rigger and not __hypr_local then __hypr_local = true; dofile((os.getenv("XDG_CONFIG_HOME") or os.getenv("HOME") .. "/.config") .. "/hypr-local/hyprland.lua") end
```

If your dotfiles keep a file for your own lines, put it there: an update won't take it
away. In caelestia that is `~/.config/caelestia/hypr-user.lua`. The line does nothing
while rigger is on or when it stands in two places, so no key is bound twice. A `hyprland.conf`
can't load the file: write what you need there by hand.

## What stays

Rigger itself stays: uninstall ends with where the program and the `rigger` command
are and, for a clone in the usual place with no changes of yours, how to delete them.

Changes you made to the copy are not in the restored config: uninstall lists
your copies and says which ones you changed. It keeps them, and leaves `~/.config/rigger` and the state in
`~/.local/state/rigger` (delete them by hand if you want), the programs the
last rig started keep running until you log out, and the GTK theme and colours
stay as that rig set them.
