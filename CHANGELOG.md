# Changelog

What changed for someone who uses rigger, newest first. Every change adds its
line to "Unreleased" in the same commit; a release gives the section its number.

## Unreleased

- A switch no longer closes the programs you opened from the old rig's menu: Spotify,
  Steam, a terminal with what runs in it. If one can't be kept, rigger closes nothing
  and says which.
- Uninstall names your files that nothing reads any more (`hypr-local`, shared keys,
  changed keys, actions), warns first if your monitors are set there, and gives the line
  that keeps `hypr-local` working.
- The installer says in every question about rigs that Enter finishes.
- The first download shows how far it is.
- At the end of a first install you are asked whether to log out now, since rigger starts at
  the next login. Enter means no.
- Rigger is under GPL-3.0 from this version on. What came out under MIT stays under MIT.

## 0.7.2

Rigs can be taken off the list, and the commands say what they did and what to do
next. To update, run the install command from the README again.

- `rigger rigs remove <rig>` takes a rig off the list. Its folder and your settings
  for it stay, and it says where they are.
- A config that is on the list already is not added again under another name: rigger
  says which rig it is. `rigger doctor` names one that is listed twice, and says how to
  drop it or a rig whose folder is gone.
- `rigger rigs add`, `remove`, `rename` and `rigger install` say what they did and what
  to do next. In a script, `rigs add` still prints only the rig's name to standard
  output; the words go to standard error.
- `rigger check` no longer sounds as if all were well when a rig doesn't say what it
  needs: it says it can't tell, and where the rig's README is.
- The README and `rigger check` warn about a rig's own installer: while rigger is on,
  it can write over rigger's files. The page about rigs says what to run instead and
  how to put them back.
- If you have shared keys (`contract.conf`), adding a rig that has no actions for them
  says that they will do nothing there.
- Your own actions for a rig that isn't yours, in `~/.config/rigger/rigs/<rig>/actions/`,
  work now. `rigger doctor` counted them before, but the keys didn't find them.
- `rigger uninstall` warns before it changes anything when your own config needs
  rigger's files to load, and asks. Without a terminal it stops; `--force` goes on. An
  unknown option is refused now instead of being ignored.
- `rigger uninstall` says where rigger itself is and how to delete it.
- Installing over an earlier install says which copy of rigger ran and which one
  runs from now on.
- The README has separate steps for your own config and for somebody else's rig, and
  how to keep your own keys and keyboard layout in every rig.
- The pages with the details moved from `guide/` to [docs](docs/).

## 0.7.1

An old `hyprland.conf` gets a clear answer, and the README is short. To update, run
the install command from the README again.

- Adding a rig written in the old `hyprland.conf` format says so, and that it has to
  be ported to lua first, because Hyprland 0.57 and later no longer read that format.
  Before, the answer was that the folder is not a rig. The README lists which
  rigs work.
- `rigger rigs add '~/my-rig'`, with the `~` in quotes, finds the folder.
- The README is short: what rigger is, how to install it, how to add a rig. The
  details are in the [guide](docs/): keys and commands, transitions and colours, how to
  choose a rig's logo and wallpaper, how to uninstall, which rigs were tested and on
  what. The pictures are new, with a recording of a real switch.
- Rigger has a mark: at the top of the README, and small beside the name in the switcher.

## 0.7.0

Works with rigs made by other people: end-4's dots-hyprland, ML4W and Tsugumori
were tried in a virtual machine. To update, run the install command from the
README again.

Known: a rig whose config is made by its own installer (HyDE) has to be installed
that way first; end-4's wallpaper is on screen a couple of seconds before its bar;
a rig that fails while loading, after it asked for some program, may leave an empty
desktop, with rigger's keys working.

### Changed

- **The switcher takes its colours from the rig.** Any rig now gets colours of
  its own, taken from its wallpaper, where before only two were known and the
  rest were given a teal with a made-up hue. A `palette` file can name the
  colour file your shell writes, and the layout (`style`). Without that file, a
  rig that used its shell's colours until now takes them from its wallpaper. The
  names stay readable whatever the colours are.
- **The keyboard map shows a key's details beside the keys.** A click opened a
  second window over the keyboard, which hid the keys and could cut off
  "Remove". Now the panel says what each rig does with the combo, and Move,
  Remove, Change key and Put it back are there. Moving happens on the same map:
  press the new key, or Escape to keep it. The map also follows the size of its
  window: the keys and the text scale, and the panel goes below the keys where
  that leaves them larger.

### Fixed

- **A locked screen is not switched.** The lock screen belongs to the rig that
  is on: stopping the rig killed it and left the session locked, with only
  another terminal as a way out. Now the switch says to unlock first, with
  `--force` too, and does the same when Hyprland doesn't answer.
- **The switcher opens in the rig's colours at once.** It used to open in
  rigger's own and change a moment later.
- **The switcher no longer covers a finished desktop for 8 seconds** when the
  rig draws its wallpaper one layer higher (end-4 does), or starts nothing at all.
- **A rig that fails to load and starts nothing no longer leaves an empty
  screen.** The programs of the rig before stay until you go back or mend it.
- **Notifications go with their rig.** A notification daemon that D-Bus or
  systemd started (mako, swaync, dunst) stayed and showed the new rig's
  notifications in the old rig's look. A switch to another rig stops its
  service.
- **A rig that loads with an error says so.** Every stage said `ok` while the
  config had not loaded. `rigger switch` now prints `problem:` with the error,
  and the switcher shows it for a few seconds.
- **`rigger check` and `rigger doctor` name the programs a rig starts and you
  don't have**, without the rig having to declare them.
- **`rigger doctor` says when the last config load had an error**, in one line.
  It was only in `--json` before.
- **A program started by a rig's key no longer fills memory with what it
  prints.** A shell that ran for hours wrote all of its error output into the
  runtime folder; now only the last line is kept.
- **A rig whose name starts with `-` is refused**, because `rigger switch` took
  it for an option. `rigger doctor` says so for a folder of that name; give it
  another one with a `<name> = <path>` line in `rigs.conf`.
- **With `XDG_CONFIG_HOME` set**, rigger's keys, `kbm apply` and the switcher
  find rigger under it. They looked in `~/.config`.
- **A rig you moved to another folder under the same name** gets a transition
  in the switcher, like any other rig. The switcher closed at once, as for the
  rig that is on.
- **A mouse pointer at rest no longer chooses a rig.** The switcher opened
  under it, and Enter went to that card instead of the marked one. Hovering
  chooses once you move the mouse; a click works as before.
- **The installer says how to add `~/.local/bin` to your `PATH`**, with the
  line for your shell, and names the `rigger` command by its full path until
  then.
- **A linked `~/.config/hypr` survives a cut-off switch or install.** Stopped
  between removing the link and making rigger's folder, the next run forgot
  where the link led, and uninstall could not give it back.
- **A link you put where rigger's was is yours.** A switch keeps it as
  `<name>.pre-rig`, and uninstall leaves it. It used to be deleted or replaced.
  If `<name>.pre-rig` is already taken, the switch replaces the link and says
  where it led. A link of yours that already points where the rig's would is
  left as it is.
- **Running uninstall again after it was cut off** no longer removes a link it
  had just given back to you.
- **Uninstall takes `hypr-shared` last, and only rigger's own.** A link of that
  name that leads somewhere else is left, and a `hypr-shared.pre-rig` comes back.
- **A full disk stops a switch before anything changes** and names the folder
  that can't be written. The list of links and the active rig are never left
  half written.
- **With no list of a rig's programs, the old rig's stay as they are.** A
  switch whose list can't be written (a full disk) stops and starts nothing,
  instead of going by the previous rig's list. The same in a session that isn't
  rigger's yet, before you log in again after an install: there the daemons
  stage of a switch fails.
- **An update clears the "cannot open hyprland.lua" error** it could leave on
  the screen. If it is there now, run the update again.

## 0.6.1

Fixes the installation on a fresh system. If 0.6.0 already works for you, nothing
else has changed.

### Fixed

- On a system where packages were missing, the install command from the README
  ended right after installing them, with no error and nothing set up.
- **The installer installs git too**, asking first like for any other package.
  On a fresh Arch it stopped with "git is missing".

## 0.6.0

After the update, log out and back in.

If you update with a script already on your disk
(`~/.local/share/rigger/install.sh`) and it stops right after the list of
changes, run it once more: the old script has a bug that this version fixes.
The `curl` command in the README always takes the new script.

### Added

- **Your own config as a rig.** `rigger rigs add ~/.config/hypr` takes a copy
  into `~/.local/share/rigger-rigs/` and adds that. From then on you edit the
  copy. A linked config stays linked.
- **A rig can say what it needs**: a `requires` list and a `check` script, in the
  rig or on rigger's side. `rigger check <rig>` prints what is missing, and the
  switcher asks before it goes to a rig that lacks something; `rigger doctor`
  and the Health button list it too. What the rig
  can't start without stops the switch before anything changes;
  `rigger switch <rig> --force` goes anyway.
- **Four looks for a switch**: `sweep`, `snap`, `stages`, `none`, for every rig or
  for one, in the settings window or with `rigger rigs transition`.
- **Music plays on across a switch.** A player that pauses because the old rig
  took its sound engine with it is told to play again. One you paused stays
  paused.
- **A shared key (launcher, lock and the like) whose action fails at once says
  why**: a notification with the last line of the error.
- `rigger menu <rig>` opens the switcher and goes to that rig.

### Changed

- **Switching is faster.** The programs rigger started for the old rig stop all
  at once, and one that is slow to leave is asked again after a second and
  killed after 4. That can include programs opened from the old rig's
  launcher, when its shell runs them as its own.
- The switcher waits for the new rig's wallpaper on every monitor, 8 seconds at
  most, so you don't see an empty desktop.
- **Choosing the rig that is already on refreshes it.** Its config and theme are
  read again, a program from its autostart that died is started, and its shell
  keeps running. A shell the rig starts from its `session.sh` is not started
  again: switch to another rig and back.
  A notification says how it went.
- Two switches started together take turns, and the second one wins. A switch
  that is stuck is waited for 20 seconds.
- `~/.config/hypr` itself is refused as a rig: after `rigger install` that folder
  is rigger's. If your `rigs.conf` names it, rigger says which line to take out.
- The keybind map shows the keys from `~/.config/hypr-local/hyprland.lua`.
- In `rigs.conf`, a `#` after a space starts a comment.
- `rig-update` is gone. It only fitted its author's own rigs.

### Fixed

- `rigger uninstall` could stop half way without your config back. It now puts
  the config back first, in one step, and a run that was cut off is finished
  by running it again.
- An update that brought more than twenty changes stopped half way.
- A rig folder with a quote or `$(...)` in its name could run as a command.
- `kbm list` failed or printed nothing.
- With a space in the path to your home, rigger's own keys didn't work and
  login started nothing.
- A link that was in `~/.config` before rigger (from stow, say) was replaced by the rig's and
  didn't come back on uninstall. It is now kept as
  `<name>.pre-rig` and given back, like a folder. If that name is taken, the
  link is replaced and the switch says where it led.
- A rig that holds a folder named `rigger` took the place of rigger's settings.
- `rigger doctor` kept showing an error that had been fixed.
- A rig's wallpaper script that hung, hung the switcher with it.
- A failed write to `rigs.conf` or `contract.conf` was reported as done.

## 0.5.0 and earlier

See the [releases](https://github.com/shalyn42k/rigger/releases).
