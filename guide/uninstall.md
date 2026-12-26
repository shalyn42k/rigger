# Uninstalling

<!-- Checked against the code at 0.7.0. -->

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

Changes you made to the copy are not in the restored config: uninstall lists
your copies and says which ones you changed. It keeps them, and leaves `~/.config/rigger` and the state in
`~/.local/state/rigger` (delete them by hand if you want), the programs the
last rig started keep running until you log out, and the GTK theme and colours
stay as that rig set them.
