# Manual testing

What the automated tests can't cover: a real session, a clean machine, other
people's dotfiles. Go through it before calling a version ready for other
people. Tick what passed, and write down what broke and on which setup.

## 1. On this machine, after 0.5.0's security fixes

The commands behind rigger's own binds are now shell-quoted. Check them live
after `hyprctl reload` (or a switch):

- [ ] `SUPER + SHIFT + D` opens the switcher, `SUPER + SHIFT + B` the settings.
- [ ] A few contract binds work in both rigs (launcher, lock, screenshot,
      clipboard).
- [ ] Settings → those binds still read as actions ("Launcher"), and rigger's
      own read "Run: rigger menu", not a path in quotes.
- [ ] Break the rig on purpose (a typo in its `hyprland.lua`), reload: a
      "rigger: …" notification appears, and the two binds above still work.
- [ ] Open and close the switcher: `/run/user/$UID/rigger/` is empty after it
      closes.

## 2. Two monitors

- [ ] The switcher appears on both screens; arrows, Enter and Escape work
      whichever screen the cursor is on.
- [ ] After a switch both monitors keep their mode, position and refresh rate
      (from `~/.config/hypr-local/hyprland.lua`).
- [ ] Fullscreen on and off on the HDMI monitor doesn't blank it after a
      switch (`render:cm_auto_hdr = 0` comes back from hypr-local).

## 3. A clean Arch, in a VM

Set up once: virt-manager, virtio-gpu with 3D (virgl) on, `archinstall` with
Hyprland. Take a snapshot right after, and start every run from it.

Get the code in through a shared folder while the repo is private, and run
`install.sh` from that clone (or point `RIGGER_REPO` at it).

- [ ] `install.sh`: lists the missing packages and asks before `sudo pacman`.
- [ ] It asks where the rigs are; a wrong folder is refused with a reason.
- [ ] `rigger` works by name in a new terminal (`~/.local/bin` on PATH).
- [ ] Log out and in: the rig is up, both rigger binds work.
- [ ] `install.sh` again: "already up to date", no questions.
- [ ] `rigger doctor` is clean.
- [ ] `rigger uninstall`, log out and in: `~/.config` is what it was before.

## 4. Other people's dotfiles

In the VM, two or three public lua configs (none of them adapted by hand):

- [ ] Each one is found as a rig when added.
- [ ] Switch between them several times, both ways.
- [ ] After each switch: binds, bar/shell, wallpaper and theme are that rig's,
      and nothing of the previous rig is left running.
- [ ] Settings lists their binds; the counts look right.
- [ ] A rig with a broken bind: the error blames the right file (known debt
      #12: it may point at rigbinds.lua instead).

## 5. Edge cases worth one try

- [ ] A rig folder with a space and a `'` in its name: add it, switch to it.
- [ ] A user whose HOME has a space in it (a second account in the VM).
- [ ] No `grim` installed: the switch still works, without the frozen frame.
- [ ] Pressing the switcher bind twice quickly doesn't leave a stuck overlay.
