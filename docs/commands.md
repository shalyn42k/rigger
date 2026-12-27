# Keys, windows and commands

<!-- Checked against the code at 0.7.3. -->

[Back to the README](../README.md)

## Keys

| Keys | What it does |
| :--- | :--- |
| `SUPER + SHIFT + D` | Open the switcher: pick a rig and press Enter |
| `SUPER + SHIFT + B` | Open the settings window (press again to close it) |

**What you have open stays open** across a switch, also a program you started from
the old rig's menu. Some things still close with the old rig: a program with no
window, tray icon or terminal (what you copied last can be lost with one), one the
rig starts by itself, and one opened in the first three seconds after the old
shell came up. A panel you started by hand in a terminal stays with that terminal, and
a helper the old panel started late through your program stays with the program: then you
see something of the old rig next to the new one. If rigger can't keep a program, or can't tell which are yours,
it closes nothing and says why, in the switcher and in a notification: save your work,
close what it names and choose the rig again, or let rigger close them:
`rigger switch <name> --close-programs`.

**Switching** takes a few seconds, most of it the new shell starting: on a laptop 3 to 4
seconds to the wallpaper of caelestia or serpantinum, in a virtual
machine about 4 seconds to end-4's and 2.5 to a rig without a shell. A
heavy shell may draw its bar a little after the wallpaper. A still image of the old desktop gives way to
the new rig's wallpaper, which stays until the new shell has drawn its own. How it
looks is your choice: see [Choosing how a switch looks](looks.md#choosing-how-a-switch-looks).

## The settings window

![The settings window: a search through the keys of three rigs](assets/screenshots/settings.png)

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
  Also here: a rig's logo and wallpaper, the transition for every rig, and one
  per rig.
- **Health button.** Shows whether anything is wrong with your setup. It turns
  into a warning sign when something needs attention.

![The keyboard map with the panel of one key](assets/screenshots/keyboard.png)

Keys bound in `~/.config/hypr-local/hyprland.lua`, this machine's own settings,
are listed too. They are changed in that file, not from the window.

The window follows your GTK theme.

## Commands

```
rigger install          finish the installation once a rig is added; later, set it up again
rigger switch <name>    switch to a rig; the one that is on is refreshed
rigger switch <name> --force   switch without checking what the rig asks for
rigger switch <name> --close-programs   close what can't be kept, too
rigger menu [<rig>]    open the switcher; with <rig>, switch to it there
rigger status           show the active rig
rigger settings         open the settings window, or close it
rigger rigs add <path>  add a rig
rigger rigs remove <rig>  take a rig off the list; its folder stays
rigger rigs list        list the rigs, as JSON
rigger rigs rename <old> <new>   rename a rig
rigger rigs exclude <rig> <dir>  don't link this folder of the rig into ~/.config
rigger rigs include <rig> <dir>  link it again
rigger rigs logo <rig> <file | ->        choose the logo the switcher shows
rigger rigs wallpaper <rig> <file | ->   choose the wallpaper the switcher shows
rigger transition <rig> the look a switch to that rig plays, and its usual duration
rigger rigs transition <rig | --global> <name | ->   choose that look
rigger doctor           check what's wrong, if anything
rigger check <name>     list what a rig asks for and this machine lacks
rigger uninstall        undo everything; --force doesn't ask
```

`rigger rigs add` and `remove` say in words what they did. For a script, the rig's
name alone goes to standard output when that isn't a terminal; the words go to
standard error.

When the action of one of [your shared keys](rigs.md#your-own-keys-in-every-rig) fails within two seconds (its shell isn't
running, a program it needs is missing), rigger shows a notification with the
action's last error line instead of doing nothing. `RIGDO_WATCH` sets that
window in seconds; an action still running after it is left alone.

## Reporting a problem

Open an [issue](https://github.com/shalyn42k/rigger/issues) and say what you did,
what you expected and what happened. Add the output of `rigger doctor`, and which
rig it is, with a link if it is public. If a switch went wrong, add
`~/.local/state/rigger/last-switch` too: it says how long each step took.

Read both before you post them. They hold no passwords or keys of their own, but
they do show the paths of your rigs, with your user name in them, the names of
rigs and of files in `~/.config/hypr`, and the last error of a config, word for
word, which may quote a line of it.
