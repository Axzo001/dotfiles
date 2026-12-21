# dotfiles

My personal workstation setup for **Arch Linux**, **Fedora Workstation**, and **Windows 11** (PowerShell 7 companion).

An all-in-one dotfiles repository featuring a teal/mint terminal experience, GNOME desktop aesthetics & extensions, developer configs (Zed, Starship, Atuin, Fastfetch), Arch laptop performance tweaks (`tweakctl.sh`), custom wallpapers, and a Windows PowerShell 7 equivalent setup.

![Showcase](assets/showcase.png)

## Installation (Linux)

```bash
git clone https://github.com/Axzo001/dotfiles.git
cd dotfiles
chmod +x install.sh
./install.sh
```

### Interactive Installer Options

When running `./install.sh`, you can choose:
* **1) Full Workstation Setup** — Complete setup with terminal, configs, Hatter icons, wallpapers, GNOME extensions, apps, and Spotify + SpotX
* **2) Terminal Setup Only** — Zsh, OMZ, plugins, Starship, Fastfetch, Atuin, and terminal profiles
* **3) Desktop & Wallpapers** — Install Hatter-Blue icon theme, dark mode, and custom dark wallpapers
* **4) GNOME Extensions Suite** — Install Extension Manager GUI and active GNOME extensions
* **5) Productivity Suite** — Install Zed, Antigravity + CLI, Android Studio, and ONLYOFFICE
* **6) Spotify & SpotX-Bash** — Install Spotify client and run SpotX-Bash for ad-blocking and UI enhancements
* **7) Deploy Configs Only** — Sync `.zshrc`, `starship.toml`, `fastfetch`, `atuin`, `zed`, and terminal configs

The installer automatically detects your distribution, builds `paru` or `yay` if missing on Arch Linux, downloads JetBrainsMono Nerd Font, and handles terminal selection (GNOME Console or Ghostty).

## Windows 11 Companion Setup (`windows/`)

To recreate the exact same terminal & CLI workflow on Windows 11:

```powershell
# 1. Install terminal tools, CLI utilities, dev tools, and JetBrainsMono Nerd Font
.\windows\install-apps.ps1

# 2. Copy PowerShell 7 profile and Starship/Fastfetch/Atuin configs
New-Item -ItemType Directory -Force "$HOME\Documents\PowerShell", "$HOME\.config\fastfetch", "$HOME\.config\atuin" | Out-Null
Copy-Item .\windows\Microsoft.PowerShell_profile.ps1 "$HOME\Documents\PowerShell\Microsoft.PowerShell_profile.ps1"
Copy-Item .\config\starship.toml "$HOME\.config\starship.toml"
Copy-Item .\config\fastfetch.jsonc "$HOME\.config\fastfetch\config.jsonc"
Copy-Item .\config\atuin.toml "$HOME\.config\atuin\config.toml"
```

## What's Included

* **Shell & Prompt**: Zsh + Oh My Zsh (Linux) and PowerShell 7 + PSReadLine/PSFzf (Windows) with Starship prompt.
* **Terminal**: Dark teal/night profiles for GNOME Console, Ghostty, and Windows Terminal.
* **Editor Config (`config/zed/`)**: Sanitized Zed `settings.json` (Adwaita Dark, VSCode Icons, auto-install extensions, MCP server templates) and `keymap.json`.
* **System Info & History**: Fastfetch (`config/fastfetch.jsonc`) and Atuin (`config/atuin.toml`).
* **Icons & Themes**: [Hatter Icon Theme](https://github.com/Mibea/Hatter) (`Hatter-Blue`, dark mode, blue accent).
* **Workstation Wallpapers**:
  * **Creation of Adam** — Matrix-style dot hand art on pitch-black background
  * **Arch Linux Monochrome Cubes** — 3D geometric glass cube rendering with Arch branding
* **GNOME Extensions & Manager**:
  * **Extension Manager** — Native GUI for managing GNOME extensions
  * **AppIndicator Support** — System tray icons in top bar
  * **Blur my Shell** — Blur effect on panel and overview
  * **Caffeine** — Quick toggle to inhibit screen sleep/lock
  * **GSConnect** — Wireless Android integration (auto-configures ports 1714–1764 TCP/UDP)
  * **Dash to Dock** — Dock integration
  * **Touchpad Gesture Customization** — Custom Wayland touchpad gestures
  * **Bluetooth Battery Meter** — Battery indicators for Bluetooth devices
* **Arch Laptop Tweaks (`scripts/`)**: `tweakctl.sh` & `tweaks.conf` for auto refresh rate (60/144 Hz AC/battery), Steam GPU offload, BBR/gaming sysctl, ZRAM `zstd`, journald caps, Wi-Fi regdom/DNS/fstrim, and silent boot.
* **CLI Power Tools**: `eza`, `bat`, `zoxide`, `ripgrep`, `fd`, `fzf`, `btop`, and `jq`.

## Quick Aliases & Helpers

* `pins`, `pupd`, `prem`, `psrc`, `pclean`, `porphan` — Package management (`paru` / `dnf` on Linux; `winget` on Windows)
* `gac "<msg>"` — Fast stage all and commit (`git add -A && git commit -m`)
* `mkcd <dir>` — Make directory and `cd` directly into it
* `up <n>` — Go up `n` parent directories (e.g. `up 3`)
* `preview` — Interactive fuzzy file finder with live syntax preview
* `z <dir>` — Instant smart directory jumping via Zoxide
