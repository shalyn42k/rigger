# Colours, logos

<!-- Checked against the code at 0.7.5. -->

[Back to the README](../README.md)

## What a switch looks like

The old desktop is swept away from one side. The edge moves fast at first and
slows down, and arrives about when the new desktop is drawn; its pace comes from
how long your last switches to that rig took. The new wallpaper then holds until
the new shell has drawn the same one on every screen.

A `transition` file left from an older rigger is not read any more; you can
delete it.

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
| ![The switcher over caelestia, in blue](assets/screenshots/switcher.png) | ![The switcher over end-4, in purple](assets/screenshots/switcher-end-4.png) | ![The switcher over serpantinum, in green](assets/screenshots/switcher-serpantinum.png) |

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
