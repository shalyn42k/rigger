# Telling rigger what a rig needs

<!-- Checked against the code at 0.7.4. -->

[Back to the README](../README.md)

A rig can say what it needs, and rigger tells you what is missing. Put a file
called `requires` in the rig's folder, or in
`~/.config/rigger/rigs/<name>/` if the rig isn't yours (rigger's copy wins):

```
# <kind> <value> [| how to get it] [| what breaks without it]
bin  matugen | sudo pacman -S matugen | colours don't follow the wallpaper
font Material Symbols Rounded | sudo pacman -S ttf-material-symbols-variable | icons show as boxes
file ~/.config/quickshell/shell/shell.qml
!libs /usr/lib/qt6/qml/MyPlugin | rebuild the plugin | the shell doesn't start
```

- `bin` is a command on your `PATH` (a name only, no `/`), `font` a font family,
  `file` a path (`~/` works), and `libs` a folder whose `*.so` files, up to
  three levels down, must find all their libraries. A path under `~/.config` is
  looked for where it will be once the rig is on: in the rig's own folder if the rig
  brings that one, otherwise in yours, even if the rig before had put it aside.
- A `!` in front means the rig can't run without it. Anything else is a warning.
- Lines starting with `#` are comments. A line rigger can't read is reported
  with its line number, and never stops anything.

For what a list can't say, add an executable file called `check` next to it.
Rigger runs it with the rig's folder as its first argument and gives it five
seconds. Each line it prints as `need <what> | <how> | <effect>` (or `!need ...`
for a fatal one) is reported; other output is ignored. It sees `~/.config` as it is
now, with the links of the rig that is on.

![rigger check names what is missing and how to get it](assets/screenshots/check.png)

`rigger check <name>` prints what is missing. For a rig with neither file it says that
it can't tell, and where the rig's README is. It exits 0 when nothing is known to be missing,
1 when there are only warnings, and 2 when something fatal is missing; add
`--json` for a machine-readable list. `rigger doctor` and the settings window's
Health button show the same needs. Rigger never installs anything and never
runs the "how to get it" text. A rig's `check` is code from the rig, like the
rest of it.

`rigger switch` runs the same check first. A missing thing the rig marked with
`!` stops the switch before anything is changed; anything else is printed as a
warning and the switch goes on. The switcher asks you before it switches to a
rig with something missing: Enter switches anyway (only when nothing fatal is
missing), Esc stays. `rigger switch <name> --force` skips the check, for example
to get back to a rig whose check is wrong.

`rigger check <name>` and `rigger doctor` also read the commands a rig starts by
itself and print `starts, but not installed: …` for the programs you don't have.
It is a guess from the first word of each command, so it never stops a switch or
changes an exit code. Reading the commands runs the rig's config, as adding it
does; what the rig does at the start of a session is only listed, not done.

A locked screen is not switched, with `--force` or without: the lock screen is
a program of the rig that is on, and stopping it would leave you locked out.
Unlock, then switch. It is refused as well when Hyprland doesn't say whether the
screen is locked.

A notification daemon started as a user service (mako, swaync, dunst) is
stopped when you switch to another rig, so the new rig's own one can take over.
A notification sent before the new shell is up starts it again.

If the config had an error while loading, `rigger switch` prints it on a
`problem:` line and the switcher shows it over the new wallpaper for 4 seconds.
The rig is on all the same, and the exit code stays 0.
