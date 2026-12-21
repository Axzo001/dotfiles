# ==============================================================================
# Windows 11 Workstation Setup (Winget + JetBrainsMono Nerd Font + PS Modules)
# Usage: .\windows\install-apps.ps1 [-IncludeHeavyDev] [-RunSpotX]
# ==============================================================================
param(
    [switch]$IncludeHeavyDev,
    [switch]$RunSpotX
)

$ErrorActionPreference = "Continue"

$apps = @(
    # Terminal & Shell CLI
    "Microsoft.PowerShell",
    "Microsoft.WindowsTerminal",
    "Starship.Starship",
    "ajeetdsouza.zoxide",
    "Atuinsh.Atuin",
    "eza-community.eza",
    "sharkdp.bat",
    "sharkdp.fd",
    "junegunn.fzf",
    "BurntSushi.ripgrep",
    "Fastfetch-cli.Fastfetch",
    "aristocratos.btop4win",
    "jqlang.jq",

    # Dev, Coding & AI
    "Git.Git",
    "GitHub.cli",
    "OpenJS.NodeJS.LTS",
    "Python.Python.3.12",
    "Rustlang.Rustup",
    "astral-sh.uv",
    "GnuPG.Gpg4win",
    "Google.PlatformTools",
    "ZedIndustries.Zed",
    "Google.Antigravity",
    "Obsidian.Obsidian",

    # Media, Utility & Gaming
    "OBSProject.OBSStudio",
    "NuvioMedia.NuvioDesktop",
    "ente-io.auth-desktop",
    "7zip.7zip",
    "Mozilla.Firefox",
    "Spotify.Spotify",
    "Valve.Steam",
    "Froststrap.Froststrap",
    "FreesmTeam.FreesmLauncher"
)

if ($IncludeHeavyDev) {
    $apps += @("Nvidia.CUDA", "RedHat.Podman-Desktop")
}

winget source update
foreach ($id in $apps) {
    Write-Host "Installing $id..." -ForegroundColor Cyan
    winget install -e --id $id --accept-package-agreements --accept-source-agreements --silent
}

# Install JetBrainsMono Nerd Font (CurrentUser)
$fontDir = "$env:LOCALAPPDATA\Microsoft\Windows\Fonts"
if (-not (Get-ChildItem -Path $fontDir -Filter "JetBrainsMonoNerdFont*.ttf" -ErrorAction SilentlyContinue)) {
    New-Item -ItemType Directory -Force -Path $fontDir | Out-Null
    $zip = "$env:TEMP\JetBrainsMonoNerdFont.zip"
    $dir = "$env:TEMP\JetBrainsMonoNerdFont"
    Invoke-WebRequest -Uri "https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.zip" -OutFile $zip -UseBasicParsing
    Expand-Archive -Path $zip -DestinationPath $dir -Force
    $reg = "HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Fonts"
    Get-ChildItem -Path $dir -Filter "*.ttf" | Where-Object { $_.Name -notmatch "Windows Compatible" } | ForEach-Object {
        $dest = Join-Path $fontDir $_.Name
        Copy-Item $_.FullName $dest -Force
        New-ItemProperty -Path $reg -Name "$($_.BaseName) (TrueType)" -Value $dest -PropertyType String -Force | Out-Null
    }
    Remove-Item $zip, $dir -Recurse -Force -ErrorAction SilentlyContinue
}

# PowerShell Modules
if (Get-Command pwsh -ErrorAction SilentlyContinue) {
    & pwsh -NoProfile -Command {
        Set-PSRepository -Name PSGallery -InstallationPolicy Trusted -ErrorAction SilentlyContinue
        Install-Module -Name PSReadLine, PSFzf -Scope CurrentUser -Force -AllowClobber
    }
}

if ($RunSpotX) {
    Stop-Process -Name Spotify -Force -ErrorAction SilentlyContinue
    iex "& { $(iwr -useb 'https://raw.githubusercontent.com/SpotX-Official/SpotX/refs/heads/main/run.ps1') } -new_theme"
}
