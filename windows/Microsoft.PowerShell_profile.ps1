# ==============================================================================
# PowerShell 7 Profile (Ported & Optimized from Linux .zshrc)
# Deploy to: $HOME\Documents\PowerShell\Microsoft.PowerShell_profile.ps1
# ==============================================================================

# ── Encoding & Environment ─────────────────────────────────────────────────────
[Console]::InputEncoding  = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding           = [System.Text.Encoding]::UTF8

$env:BAT_THEME = "Dracula"

if (Get-Command zed -ErrorAction SilentlyContinue) {
    $env:EDITOR = "zed --wait"
} elseif (Get-Command nvim -ErrorAction SilentlyContinue) {
    $env:EDITOR = "nvim"
} else {
    $env:EDITOR = "notepad"
}
$env:VISUAL = $env:EDITOR

foreach ($p in @(
    "$HOME\.local\bin",
    "$HOME\.cargo\bin"
)) {
    if ((Test-Path $p) -and ($env:PATH -notlike "*$p*")) {
        $env:PATH = "$p;$env:PATH"
    }
}

# ── PSReadLine (Autosuggestions + Syntax Highlighting matching .zshrc) ─────────
if (Get-Module -ListAvailable -Name PSReadLine) {
    Import-Module PSReadLine
    Set-PSReadLineOption -EditMode Emacs
    Set-PSReadLineOption -PredictionSource HistoryAndPlugin
    Set-PSReadLineOption -PredictionViewStyle InlineView
    Set-PSReadLineOption -HistoryNoDuplicates:$true
    Set-PSReadLineOption -HistorySearchCursorMovesToEnd:$true
    Set-PSReadLineOption -BellStyle None
    Set-PSReadLineOption -Colors @{
        Command            = '#00e5a0'
        Parameter          = '#00b4d8'
        Operator           = '#4dffd2'
        Variable           = '#80cbc4'
        String             = '#a5d6a7'
        Number             = '#4dffd2'
        Type               = '#80deea'
        Comment            = '#4a8080'
        Keyword            = '#00b4d8'
        Error              = '#ef5350'
        InlinePrediction   = '#4a8080'
        Member             = '#4dffd2'
    }

    Set-PSReadLineKeyHandler -Key UpArrow   -Function HistorySearchBackward
    Set-PSReadLineKeyHandler -Key DownArrow -Function HistorySearchForward
    Set-PSReadLineKeyHandler -Key Ctrl+p    -Function HistorySearchBackward
    Set-PSReadLineKeyHandler -Key Ctrl+n    -Function HistorySearchForward
    Set-PSReadLineKeyHandler -Key Tab       -Function MenuComplete
}

# ── FZF Configuration ──────────────────────────────────────────────────────────
$env:FZF_DEFAULT_OPTS = @"
--height=50%
--layout=reverse
--border=rounded
--prompt='❯ '
--pointer='▶'
--marker='✓'
--preview-window=border-rounded
"@
$env:FZF_DEFAULT_COMMAND = "fd --type f --hidden --follow --exclude .git --exclude node_modules"
$env:FZF_CTRL_T_COMMAND  = $env:FZF_DEFAULT_COMMAND
$env:FZF_ALT_C_COMMAND   = "fd --type d --hidden --follow --exclude .git --exclude node_modules"
$env:FZF_CTRL_T_OPTS     = "--preview 'bat --color=always --style=numbers --line-range :80 {}'"
$env:FZF_ALT_C_OPTS      = "--preview 'eza --color=always --icons --tree --level=2 {}'"

if (Get-Module -ListAvailable -Name PSFzf) {
    Import-Module PSFzf
    Set-PsFzfOption -PSReadlineChordProvider 'Ctrl+t'
    Set-PsFzfOption -EnableAliasFuzzyEdit:$false
}

# ── Remove conflicting built-in PowerShell aliases ─────────────────────────────
foreach ($aliasName in @('ls', 'cat', 'gc', 'gp', 'gl', 'gm', 'gcb', 'cd')) {
    if (Test-Path "Alias:$aliasName") {
        Remove-Item "Alias:$aliasName" -Force -ErrorAction SilentlyContinue
    }
}
Set-Alias -Name cd -Value Set-Location -Option AllScope

# ── Navigation ─────────────────────────────────────────────────────────────────
function ..  { Set-Location .. }
function ... { Set-Location ..\.. }
function up {
    param([int]$Levels = 1)
    Set-Location ("..\" * $Levels)
}
function mkcd {
    param([Parameter(Mandatory)][string]$Path)
    New-Item -ItemType Directory -Force -Path $Path | Out-Null
    Set-Location $Path
}
function mkd {
    param([Parameter(Mandatory)][string]$Path)
    New-Item -ItemType Directory -Force -Path $Path
}

# ── Better LS (eza) ────────────────────────────────────────────────────────────
if (Get-Command eza -ErrorAction SilentlyContinue) {
    function ls    { eza --icons --group-directories-first --color=always @args }
    function ll    { eza --icons --group-directories-first --color=always -lh @args }
    function la    { eza --icons --group-directories-first --color=always -lah @args }
    function lt    { eza --icons --group-directories-first --color=always --tree --level=2 @args }
    function l     { eza --icons --group-directories-first --color=always -1 @args }
    function lsize { eza --icons --color=always -lah --sort=size @args }
    function lmod  { eza --icons --color=always -lah --sort=modified @args }
} else {
    Set-Alias -Name ls -Value Get-ChildItem
}

# ── Better Cat (bat) ───────────────────────────────────────────────────────────
if (Get-Command bat -ErrorAction SilentlyContinue) {
    function cat  { bat --paging=never @args }
    function catp { bat @args }
    function cath { bat -l help @args }
} else {
    Set-Alias -Name cat -Value Get-Content
}

# ── Better Find & Grep (fd, rg) ────────────────────────────────────────────────
function fdf { fd --type f @args }
function fdd { fd --type d @args }
function rgf { rg --files-with-matches @args }

# ── System & Utilities ─────────────────────────────────────────────────────────
if (Get-Command btop4win -ErrorAction SilentlyContinue) {
    Set-Alias -Name top  -Value btop4win
    Set-Alias -Name btop -Value btop4win
}
if (Get-Command fastfetch -ErrorAction SilentlyContinue) {
    Set-Alias -Name fetch -Value fastfetch
}
function c { Clear-Host }
function h { Get-History | Select-Object -Last 30 }
function hg {
    param([string]$Pattern)
    Get-History | Select-String $Pattern
}
function df {
    Get-PSDrive -PSProvider FileSystem |
        Select-Object Name,
            @{N='Used(GB)';E={[math]::Round($_.Used/1GB,2)}},
            @{N='Free(GB)';E={[math]::Round($_.Free/1GB,2)}},
            @{N='Total(GB)';E={[math]::Round(($_.Used+$_.Free)/1GB,2)}} |
        Format-Table -AutoSize
}
function du {
    param([string]$Path = ".")
    $bytes = (Get-ChildItem -Path $Path -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
    "{0:N2} MB  {1}" -f ($bytes / 1MB), $Path
}
function psa {
    param([string]$Pattern)
    Get-Process | Where-Object { $_.ProcessName -match $Pattern }
}
function serve {
    param([int]$Port = 8080)
    python -m http.server $Port
}

# ── Config Shortcuts ───────────────────────────────────────────────────────────
function reload      { . $PROFILE; Write-Host "✅ PowerShell profile reloaded" -ForegroundColor Green }
function psconfig    { Invoke-Expression "$env:EDITOR `"$PROFILE`"" }
function starconfig  { Invoke-Expression "$env:EDITOR `"$HOME\.config\starship.toml`"" }
function fetchconfig { Invoke-Expression "$env:EDITOR `"$HOME\.config\fastfetch\config.jsonc`"" }

# ── Package Manager Shortcuts (winget) ─────────────────────────────────────────
function pins  { winget install --accept-source-agreements --accept-package-agreements @args }
function pupd  { winget upgrade --all --accept-source-agreements --accept-package-agreements @args }
function psrc  { winget search @args }
function prem  { winget uninstall @args }
function plist { winget list @args }
function pinfo { winget show @args }

# ── Git Shortcuts ──────────────────────────────────────────────────────────────
Set-Alias -Name g -Value git
function gst    { git status @args }
function gco    { git checkout @args }
function gcob   { git checkout -b @args }
function gcom   { git commit -m ($args -join ' ') }
function gcoa   { git commit --amend --no-edit @args }
function gaa    { git add --all @args }
function gp     { git push @args }
function gpf    { git push --force-with-lease @args }
function gps    { git push --set-upstream origin HEAD @args }
function gpl    { git pull @args }
function gplr   { git pull --rebase @args }
function gf     { git fetch --all --prune @args }
function glog   { git log --oneline --graph --decorate --all -20 @args }
function gdiff  { git diff @args }
function gds    { git diff --staged @args }
function grb    { git rebase @args }
function gri    { git rebase -i @args }
function grs    { git reset --soft HEAD~1 @args }
function grh    { git reset --hard @args }
function gstash { git stash @args }
function gstp   { git stash pop @args }
function gstl   { git stash list @args }
function gbr    { git branch -av @args }
function gbrd   { git branch -d @args }
function gclone { git clone @args }
function gac    { git add -A; if ($LASTEXITCODE -eq 0) { git commit -m ($args -join ' ') } }

# ── Network ────────────────────────────────────────────────────────────────────
function myip    { (Invoke-RestMethod -Uri "https://ifconfig.me/ip").Trim() }
function localip { Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.InterfaceAlias -notmatch 'Loopback' -and $_.IPAddress -notlike '169.254.*' } | Select-Object InterfaceAlias, IPAddress | Format-Table -AutoSize }
function ports   { Get-NetTCPConnection -State Listen | Select-Object LocalAddress, LocalPort, OwningProcess, @{N='Process';E={(Get-Process -Id $_.OwningProcess -ErrorAction SilentlyContinue).ProcessName}} | Sort-Object LocalPort | Format-Table -AutoSize }
function weather { (Invoke-WebRequest -Uri "https://wttr.in/?0" -UseBasicParsing).Content }

# ── Helper Functions ───────────────────────────────────────────────────────────
function preview {
    fzf --preview 'bat --color=always --style=numbers {}' `
        --preview-window='right:60%' `
        --bind='enter:execute(bat --paging=always {})'
}
function fh {
    $cmd = (Get-Content (Get-PSReadLineOption).HistorySavePath -ErrorAction SilentlyContinue) |
        Select-Object -Unique |
        fzf --tac --no-sort
    if ($cmd) { Invoke-Expression $cmd }
}

# ── Tool Initializations ───────────────────────────────────────────────────────
if (Get-Command starship -ErrorAction SilentlyContinue) {
    Invoke-Expression (& starship init powershell)
}
if (Get-Command zoxide -ErrorAction SilentlyContinue) {
    Invoke-Expression (& { (zoxide init powershell --cmd z | Out-String) })
}
if (Get-Command atuin -ErrorAction SilentlyContinue) {
    Invoke-Expression (& { (atuin init powershell --disable-up-arrow | Out-String) })
}

# ── Greeting ───────────────────────────────────────────────────────────────────
if ($Host.Name -eq 'ConsoleHost' -and (Get-Command fastfetch -ErrorAction SilentlyContinue)) {
    fastfetch
}
