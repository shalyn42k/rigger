# Uninstalling

<!-- Checked against the code at 0.7.2. -->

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

Rigger itself stays: uninstall ends with where the program and the `rigger` command
are and, for a clone in the usual place with no changes of yours, how to delete them.

Changes you made to the copy are not in the restored config: uninstall lists
your copies and says which ones you changed. It keeps them, and leaves `~/.config/rigger` and the state in
`~/.local/state/rigger` (delete them by hand if you want), the programs the
last rig started keep running until you log out, and the GTK theme and colours
stay as that rig set them.
