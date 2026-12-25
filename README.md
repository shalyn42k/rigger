# Rigger

<!-- Checked against the code at 0.7.0. -->

Switch your whole Hyprland desktop (config, keybinds, theme, shell) with one
keypress, without logging out. See and change every rig's keybinds in one window.

![Rigger's settings window with the keyboard map open](assets/preview.png)

A **rig** is one complete desktop: someone's dotfiles, a ricing project, or your
own setup. Rigger doesn't ship any rigs. You point it at folders you already
have, and it switches between them. Nothing inside a rig is ever modified.

**Adding a rig runs its code.** Hyprland's lua configs are programs, and rigger
runs one to read its keys, even before you switch to it. Add only dotfiles you
trust.

## Install

You need Arch Linux and Hyprland with the lua config. Rigs written in the older
`hyprland.conf` format aren't supported yet.

```bash
curl -fsSL https://raw.githubusercontent.com/shalyn42k/rigger/main/install.sh | bash
```

The installer installs the missing packages (it asks first), adds the `rigger`
command, and asks where your rigs are: one rig's folder, or a folder that holds
several. Rigger finds each rig's Hyprland config by itself, up to three folders
deep. Then log out and back in. If `~/.local/bin` isn't on your `PATH`, the
installer shows the line that adds it for your shell; it doesn't write it.

**To update**, run the same command again. It shows what changed, and it
won't touch the code if you edited it. [CHANGELOG.md](CHANGELOG.md) says what
each version brings.

To add rigs later, use the folder button in the settings window, or list them
in `~/.config/rigger/rigs.conf`:

```
rigs = ~/dotfiles/rigs              # every rig inside this folder
Work = ~/src/work-dotfiles          # or a single rig, under a name you choose (not "-...")
```

### Your own config and a second one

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

### Somebody else's rig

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

end-4's dots-hyprland, ML4W and Tsugumori were tried this way in a virtual
machine. Tsugumori locks the screen when it starts: unlock it before you switch
away.

If a rig comes up empty, its config probably failed while loading. `SUPER +
SHIFT + D` still opens the switcher, so you can go back, and `rigger doctor` says
what the error was.

A `#` after a space in `rigs.conf` starts a comment.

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

## Use

| Keys | What it does |
| :--- | :--- |
| `SUPER + SHIFT + D` | Open the switcher: pick a rig and press Enter |
| `SUPER + SHIFT + B` | Open the settings window (press again to close it) |

![The switcher](assets/screenshots/switcher.png)

**Switching** takes a few seconds, most of it the new shell starting: in a virtual
machine about 4 seconds to end-4's wallpaper and 2.5 to a rig without a shell. A
heavy shell may draw its bar a little after the wallpaper. A still image of the old desktop gives way to
the new rig's wallpaper, which stays until the new shell has drawn its own. How it
looks is your choice: see [Choosing how a switch looks](#choosing-how-a-switch-looks).

![The settings window](assets/screenshots/settings.png)

**The settings window** lists every key combo in every rig, in plain words:

- **Search and filter.** Type to search by what a bind does or by its keys,
  for example `super+q`. The two menus at the top filter by rig and by category.
- **Change a bind.** Double-click a row to move the bind to another key, remove
  it, or put it back. The rig's own files are never edited.
- **Keyboard button (⌨).** The keyboard map: which keys are free and which are
  taken, for the modifiers you select. Click a key and the panel beside the
  keys says what each rig does with it (rigs that do the same share a line),
  and moves, removes or puts back a bind there, or changes the key of an action
  every rig shares. After **Move**, press the new
  key on the map; **Cancel** or Escape keeps things as they were. The keys grow
  and shrink with the window; where that leaves them larger, as in a narrow or
  tall window, the panel goes below them.
- **Folder button.** Add a rig by picking its folder, rename it, or switch to it.
  Also here: the transition for every rig, and one per rig.
- **Health button.** Shows whether anything is wrong with your setup. It turns
  into a warning sign when something needs attention.

Keys bound in `~/.config/hypr-local/hyprland.lua`, this machine's own settings,
are listed too. They are changed in that file, not from the window.

The window follows your GTK theme.

## Choosing how a switch looks

The switcher plays one of four transitions while a switch runs:

| Name | What you see |
| :--- | :--- |
| `sweep` (default) | The old desktop is swept away from one side. The edge moves fast at first and slows down, and arrives about when the new desktop is drawn; the new wallpaper then holds until the new shell has drawn the same one |
| `snap` | A quick sweep (about 0.6 s), then the new wallpaper drifts slowly with a thin progress mark until the new shell is up |
| `stages` | The edge advances one step each time a stage of the switch finishes, and never moves on its own |
| `none` | No sweep: the new wallpaper cuts in at once and holds |

Write the name, alone, in a file called `transition`. The first file found wins:

1. `~/.config/rigger/rigs/<rig>/transition`, your choice for switching to that rig;
2. `transition` in the rig's own folder, the rig author's choice (rigger only
   reads it);
3. `~/.config/rigger/transition`, your choice for every rig;
4. otherwise `sweep`.

Blank lines and lines starting with `#` are ignored. A word that is not one of
the four is reported on stderr by `rigger transition`, and the switch plays
`sweep`. The settings window's Rigs dialog sets the per-rig and the global file
for you (`Default` removes the file); `rigger rigs transition <rig | --global>
<name | ->` does the same from a shell.

`rigger transition <rig>` prints what the switcher will do for a switch to that
rig, as `<name> <milliseconds>`. The number is how long such a switch usually
takes to put the new wallpaper on screen (the median over your last ten
switches to that rig, from `~/.local/state/rigger/last-switch*`; 0 with no
history), which `sweep` uses to set its pace.

Whatever the transition, the overlay leaves only when the new rig's wallpaper is
on every screen; that part is not a choice.

## The switcher's colours

The switcher is painted in the colours of the rig you are on, and a switch plays
in the colours of the rig you are going to. They are the first of these:

1. the JSON file the rig's `palette` file names;
2. colours taken from the rig's wallpaper: the most colourful one becomes the
   accent, and a grey picture gives grey;
3. rigger's own teal, when the rig has no wallpaper.

The colours of a wallpaper are remembered until the picture changes. The first
time, the switcher waits for them for a moment; if they take too long, or the
picture can't be read, it opens in grey. A colour that would be hard to read is
made lighter or darker.

`palette` goes in `~/.config/rigger/rigs/<name>/`, or in the rig's folder
(rigger's copy wins):

```
# the colour file your shell writes (~/ works)
~/.local/state/myshell/colours.json
# optional: how the switcher lays the rig out: grid, serpentine or drift
style grid
```

Both lines are optional. Without `style`, the layout is picked from the rig's
role or name. The path must be absolute or start with `~/`.

The JSON may hold Material names (`primary`, `surface`, `surfaceContainer`,
`onSurface`, …) or Catppuccin names (`blue`, `base`, `text`, …), at the top
level or under `colours` or `colors`. It needs at least `primary` and `surface`
(or `blue` and `base`). A colour is six hex digits, with or without `#`; one
that is missing is derived from those two. At most 256 KiB of the file is read.
Taking colours from a wallpaper needs a Quickshell with `ColorQuantizer`;
without it such a rig stays teal.

## Telling rigger what a rig needs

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
  three levels down, must find all their libraries.
- A `!` in front means the rig can't run without it. Anything else is a warning.
- Lines starting with `#` are comments. A line rigger can't read is reported
  with its line number, and never stops anything.

For what a list can't say, add an executable file called `check` next to it.
Rigger runs it with the rig's folder as its first argument and gives it five
seconds. Each line it prints as `need <what> | <how> | <effect>` (or `!need ...`
for a fatal one) is reported; other output is ignored.

`rigger check <name>` prints what is missing. It exits 0 when nothing is,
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

## Commands

```
rigger switch <name>    switch to a rig; the one that is on is refreshed
rigger switch <name> --force   switch without checking what the rig asks for
rigger menu [<rig>]    open the switcher; with <rig>, switch to it there
rigger status           show the active rig
rigger rigs add <path>  add a rig
rigger transition <rig> the look a switch to that rig plays, and its usual duration
rigger rigs transition <rig | --global> <name | ->   choose that look
rigger doctor           check what's wrong, if anything
rigger check <name>     list what a rig asks for and this machine lacks
rigger uninstall        undo everything
```

When a contract key's action fails within two seconds (its shell isn't
running, a program it needs is missing), rigger shows a notification with the
action's last error line instead of doing nothing. `RIGDO_WATCH` sets that
window in seconds; an action still running after it is left alone.

## License

[MIT](LICENSE).

---

P.S. The settings window, its keyboard map in particular, was inspired by
[hyprKCS](https://github.com/kosa12/hyprKCS), a keybind manager for Hyprland.
LLMs were used while developing this project.
