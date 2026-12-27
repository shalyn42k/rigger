# Tested on

<!-- Checked against the code at 0.7.3. -->

[Back to the README](../README.md)

Rigger 0.7.0, December 2026.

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

Not tested: distributions other than Arch, older versions of Hyprland and
Quickshell, a machine with only AMD or Intel graphics, plugging a monitor in or
out during a switch, and installing from the AUR (there is no package there yet).
