# Tested on

<!-- Checked against the code at 0.7.5. -->

[Back to the README](../README.md)

Rigger 0.7.0, December 2026. What was repeated later is below the table.

| Rig | Version | Where | What was checked | What wasn't |
| :--- | :--- | :--- | :--- | :--- |
| [caelestia](https://github.com/caelestia-dots/caelestia), adapted | 24 December 2026 | laptop | Daily use: switching both ways, colours, keys | The original dotfiles, unchanged |
| [serpantinum](https://github.com/ilyamiro/serpantinum), adapted | 24 December 2026 | laptop | Daily use: switching both ways, colours, keys | The original dotfiles, unchanged |
| [end-4's dots-hyprland](https://github.com/end-4/dots-hyprland) | `cbd6bd0` | virtual machine | Switching there and back, wallpaper, bar, notifications, its lock screen | Daily use |
| [ML4W](https://github.com/mylinuxforwork/dotfiles) | `cf1b0f1` | virtual machine | Switching there and back, wallpaper, bar | Daily use, its lock screen |
| [Tsugumori](https://github.com/Aleph1-9012/Tsugumori) | `a554ecd` | virtual machine | Switching there and back, bar, its lock screen: no switch while it is locked | Daily use; some icons were empty squares, probably a missing font |
| [HyDE](https://github.com/HyDE-Project/HyDE) | `cc82455` | virtual machine | Doesn't come up without its own installer; rigger says why | HyDE after its installer |

- **Laptop:** Arch Linux with the CachyOS kernel 7.4.0, Hyprland 0.57.2,
  Quickshell 0.3.2, NVIDIA GeForce RTX 4070 (driver 620.85) and AMD Radeon
  graphics, its own screen and a second monitor. That a locked screen isn't
  switched was checked here too.
- **Virtual machine:** the Arch Linux cloud image of 15 December 2026, kernel
  7.3.8, Hyprland 0.57.2, Quickshell 0.3.2, virtual graphics (virtio), one screen.

**On rigger 0.7.3, in the virtual machine:** switching between caelestia and serpantinum
both ways with Spotify, a terminal, tmux and vim opened from the rig's menu; installing on
a clean Arch, updating from 0.7.2 and uninstalling. The other rigs were not repeated.

**On rigger 0.7.4:** switching between caelestia and serpantinum both ways on the laptop.
In the virtual machine, with rigs that have no shell of their own: installing on a clean
Arch, logging in, switching, updating from 0.7.3 and uninstalling, and opening the switcher
and the settings by their keys while `contract.conf` couldn't be read.

**On 0.7.5 before its release, in the virtual machine:** the original serpantinum (the
package from its own repository, not its installer) and end-4 (`./setup install-deps`),
each on a clean system: adding, the panel on the screen, switching there and back twice,
uninstalling. The later fix to how a rig's needs are judged was tried there by switching
from end-4 to a rig with such a need and back.

**On 0.7.5 before its release, on the laptop:** switching between caelestia, end-4 and
serpantinum, from end-4 straight to caelestia too.

**How long a switch takes.** Ten switches between caelestia and serpantinum on the laptop,
27 December 2026, rigger 0.7.2: 3.0 to 4.0 seconds until the switcher began to fade out.
The commands behind it were done after 1.0 to 1.5 seconds, once after 2.8.

Not tested: distributions other than Arch, older versions of Hyprland and
Quickshell, a machine with only AMD or Intel graphics, plugging a monitor in or
out during a switch, and installing from the AUR (there is no package there yet).
