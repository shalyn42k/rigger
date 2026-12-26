# Transitions, colours, logos

<!-- Checked against the code at 0.7.1. -->

[Back to the README](../README.md)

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

| caelestia | end-4 | serpantinum |
| :---: | :---: | :---: |
| ![The switcher over caelestia, in blue](../assets/screenshots/switcher.png) | ![The switcher over end-4, in purple](../assets/screenshots/switcher-end-4.png) | ![The switcher over serpantinum, in green](../assets/screenshots/switcher-serpantinum.png) |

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

## Logo and wallpaper

The switcher shows a logo beside each rig's name, and the wallpaper of the rig
you go to while it switches. Rigger looks for both in the rig:

- **The logo** is an `.svg` or `.png` called `logo`, or named after the rig or its
  folder, in the rig's folder or in its `assets`, `images`, `img`, `docs` or
  `.github`. If there is none, a square `.svg` that is the only one in the rig's
  assets will do. Without a logo you see the first letter of the name.
- **The wallpaper** is what the rig's `theme/wallpaper` script prints, if it has
  one, then the picture its config names, then one from its wallpaper folders.

If it finds nothing, or the wrong picture, choose your own:

```
rigger rigs logo <rig> <file | ->        # svg or png
rigger rigs wallpaper <rig> <file | ->   # png, jpg, jpeg or webp
```

The file is copied to `~/.config/rigger/rigs/<rig>/`, and the rig isn't touched;
`-` forgets your choice. This changes what the switcher shows, not the wallpaper
the rig itself sets.
