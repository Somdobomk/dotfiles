# Set up this Windows PC from the dotfiles repo. Safe to run again.
#
# Usage: .\install.ps1                Install everything below
#        .\install.ps1 -SaveTerminal  Copy Windows Terminal's live settings
#                                     back into the repo, then commit them
#        .\install.ps1 -SaveApps      Save the list of installed apps to
#                                     windows\winget.json, then commit it
#
# Apps aren't installed here. On a fresh PC, run this first:
#   winget import windows\winget.json
#
# - PowerShell: $PROFILE (in OneDrive Documents) becomes a one-line file that
#   loads windows\powershell\Microsoft.PowerShell_profile.ps1 from this repo.
# - Windows Terminal: windows\terminal\settings.json is copied into place.
#   It's a copy, not a link, because Terminal replaces links when it saves.
# - Neovim: %LOCALAPPDATA%\nvim becomes a junction to shared\home\.config\nvim.
# - WezTerm: ~\.config\wezterm becomes a junction to shared\home\.config\wezterm.
# - Helix: %APPDATA%\helix becomes a junction to shared\home\.config\helix.
# - Nushell: ~\.config\nushell becomes a junction to shared\home\.config\nushell (used
#   only once Nushell is installed; PowerShell stays the default). %APPDATA%\nushell
#   gets env.nu and config.nu files that load it, so plain `nu` needs no flags.
# - Zed: %APPDATA%\Zed becomes a junction to shared\home\.config\zed.
# - Obsidian: second-brain\.obsidian becomes a junction to shared\obsidian\, if the
#   second-brain notes are cloned next to this repo.
# - Git: ~\.config\git becomes a junction to shared\home\.config\git. The email goes
#   in ~\.config\git\local (gitignored), taken from ~\.gitconfig if it has one;
#   ~\.gitconfig is then moved aside, since it would override the shared config.
# - Herdr: settings.json and the Gruvbox theme are copied into ~\.config\herdr-app (not
#   keys.json, which is Mac-only); herdr-core's config.toml into %APPDATA%\herdr-core.
# - Television: shared\home\.config\television is copied into tv's config folder,
#   next to the channels `tv update-channels` downloads.
# Anything replaced is first renamed to <name>.bak-<date>.

param([switch]$SaveTerminal, [switch]$SaveApps)

$ErrorActionPreference = 'Stop'
$WindowsDir = $PSScriptRoot
$Dotfiles = Split-Path $WindowsDir -Parent
$Stamp = Get-Date -Format 'yyyyMMdd-HHmmss'

# Store, Preview, and unpackaged installs of Windows Terminal
$TerminalSettings = @(
  "$env:LOCALAPPDATA\Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json"
  "$env:LOCALAPPDATA\Packages\Microsoft.WindowsTerminalPreview_8wekyb3d8bbwe\LocalState\settings.json"
  "$env:LOCALAPPDATA\Microsoft\Windows Terminal\settings.json"
) | Where-Object { Test-Path $_ }
$RepoTerminal = Join-Path $WindowsDir 'terminal\settings.json'

if ($SaveTerminal) {
  if (-not $TerminalSettings) { Write-Error 'Windows Terminal settings not found.' }
  Copy-Item $TerminalSettings[0] $RepoTerminal -Force
  Write-Host "Saved $($TerminalSettings[0]) to the repo. Review it with git diff."
  return
}

if ($SaveApps) {
  $Apps = Join-Path $WindowsDir 'winget.json'
  # Apps winget can't reinstall (no package in its sources) are left out
  $Output = winget export --output $Apps --accept-source-agreements --disable-interactivity
  # On failure winget leaves the old list in place, which would be saved again
  # below as if nothing had changed
  if ($LASTEXITCODE) {
    $Output | Select-Object -Last 2 | Write-Host
    Write-Error "winget export failed (exit code $LASTEXITCODE). The app list wasn't changed."
  }
  # So are runtimes and libraries: apps that need them pull them in again
  $Runtimes = '^Microsoft\.(VCRedist|VCLibs|UI\.Xaml|WindowsAppRuntime|DotNet\.(Runtime|DesktopRuntime|AspNetCore|Native)|AppInstaller)\b'
  # -DateKind String keeps CreationDate as written instead of converting it
  $List = Get-Content $Apps -Raw | ConvertFrom-Json -DateKind String
  foreach ($Source in $List.Sources) {
    $Source.Packages = @($Source.Packages | Where-Object { $_.PackageIdentifier -notmatch $Runtimes })
  }
  $List | ConvertTo-Json -Depth 10 | Set-Content $Apps -Encoding utf8
  Write-Host "Saved the app list to $Apps. Review it with git diff."
  return
}

function Backup ($Path) {
  $backup = "$Path.bak-$Stamp"
  Move-Item $Path $backup
  Write-Host "  backed up to $(Split-Path $backup -Leaf)"
}

# PowerShell profile ---------------------------------------------------------

$RepoProfile = Join-Path $WindowsDir 'powershell\Microsoft.PowerShell_profile.ps1'
$Stub = ". '$RepoProfile'"
$UserProfile = $PROFILE.CurrentUserCurrentHost
Write-Host "PowerShell profile: $UserProfile"
if ((Test-Path $UserProfile) -and (Get-Content $UserProfile -Raw).Trim() -eq $Stub) {
  Write-Host '  already set up'
} else {
  if (Test-Path $UserProfile) { Backup $UserProfile }
  New-Item -ItemType Directory -Path (Split-Path $UserProfile) -Force | Out-Null
  Set-Content $UserProfile $Stub -Encoding utf8
  Write-Host '  now loads the profile from the repo'
}

# Windows Terminal -----------------------------------------------------------

foreach ($Target in $TerminalSettings) {
  Write-Host "Windows Terminal: $Target"
  if ((Get-FileHash $Target).Hash -eq (Get-FileHash $RepoTerminal).Hash) {
    Write-Host '  already up to date'
    continue
  }
  Copy-Item $Target "$Target.bak-$Stamp"
  Write-Host "  backed up to $(Split-Path "$Target.bak-$Stamp" -Leaf)"
  Copy-Item $RepoTerminal $Target -Force
  Write-Host '  copied settings from the repo'
}
if (-not $TerminalSettings) { Write-Host 'Windows Terminal: not installed, skipped' }

# Linked folders -------------------------------------------------------------

function Link-Folder ($Name, $Path, $Target) {
  Write-Host "${Name}: $Path"
  $Existing = Get-Item $Path -Force -ErrorAction SilentlyContinue
  if ($Existing -and $Existing.LinkType -eq 'Junction' -and $Existing.Target -eq $Target) {
    Write-Host '  already linked'
    return
  }
  if ($Existing) { Backup $Path }
  New-Item -ItemType Directory -Path (Split-Path $Path) -Force | Out-Null
  # A junction needs no admin rights or Developer Mode, and works across drives
  New-Item -ItemType Junction -Path $Path -Target $Target | Out-Null
  Write-Host "  linked to $Target"
}

Link-Folder 'Neovim' (Join-Path $env:LOCALAPPDATA 'nvim') (Join-Path $Dotfiles 'shared\home\.config\nvim')
Link-Folder 'WezTerm' (Join-Path $HOME '.config\wezterm') (Join-Path $Dotfiles 'shared\home\.config\wezterm')
Link-Folder 'Helix' (Join-Path $env:APPDATA 'helix') (Join-Path $Dotfiles 'shared\home\.config\helix')
Link-Folder 'Nushell' (Join-Path $HOME '.config\nushell') (Join-Path $Dotfiles 'shared\home\.config\nushell')
# Rex reads %AppData%\rex. Linked ahead of the Windows app, which is still enroll-only in the beta
Link-Folder 'Rex' (Join-Path $env:APPDATA 'rex') (Join-Path $Dotfiles 'shared\home\.config\rex')

# Plain `nu` reads %APPDATA%\nushell, not ~\.config. File symlinks need admin or
# Developer Mode, and hard links can't cross drives, so write one-line files that
# load the linked config instead (history files stay in that folder)
$NuDir = Join-Path $env:APPDATA 'nushell'
Write-Host "Nushell: $NuDir"
New-Item -ItemType Directory -Path $NuDir -Force | Out-Null
foreach ($Name in 'env.nu', 'config.nu') {
  $File = Join-Path $NuDir $Name
  $Line = "source ~/.config/nushell/$Name"
  if ((Test-Path $File) -and (Get-Content $File -Raw).Trim() -eq $Line) { continue }
  if (Test-Path $File) { Backup $File }
  Set-Content $File $Line -Encoding utf8
  Write-Host "  $Name now loads ~\.config\nushell\$Name"
}
if (Get-Process -Name Zed -ErrorAction SilentlyContinue) {
  Write-Host "Zed: running, skipped. Close it and run this again."
} else {
  Link-Folder 'Zed' (Join-Path $env:APPDATA 'Zed') (Join-Path $Dotfiles 'shared\home\.config\zed')
}

$Vault = Join-Path (Split-Path $Dotfiles -Parent) 'second-brain'
if (-not (Test-Path $Vault)) {
  Write-Host "Obsidian: $Vault isn't cloned, skipped"
} elseif (Get-Process -Name Obsidian -ErrorAction SilentlyContinue) {
  Write-Host "Obsidian: running, skipped. Close it and run this again."
} else {
  Link-Folder 'Obsidian' (Join-Path $Vault '.obsidian') (Join-Path $Dotfiles 'shared\obsidian')
}

# Git ------------------------------------------------------------------------

Link-Folder 'Git' (Join-Path $HOME '.config\git') (Join-Path $Dotfiles 'shared\home\.config\git')
$GitLocal = Join-Path $HOME '.config\git\local'
$GitConfig = Join-Path $HOME '.gitconfig'
if (-not (Test-Path $GitLocal)) {
  $Email = if (Test-Path $GitConfig) { git config --file $GitConfig user.email }
  if ($Email) {
    Set-Content $GitLocal "[user]`n`temail = $Email" -Encoding utf8
    Write-Host "  set the email in $GitLocal from ~\.gitconfig"
  } else {
    Write-Host "  no email set: Git won't commit until you add yours with:"
    Write-Host "  git config --file `"$GitLocal`" user.email you@example.com"
  }
}
if (Test-Path $GitConfig) {
  Write-Host "Git: $GitConfig overrides the shared config"
  Backup $GitConfig
}

# Television -----------------------------------------------------------------

$RepoTv = Join-Path $Dotfiles 'shared\home\.config\television'
$Tv = Join-Path $env:LOCALAPPDATA 'television\config'
Write-Host "Television: $Tv"
New-Item -ItemType Directory -Path "$Tv\cable", "$Tv\themes" -Force | Out-Null
if ((Test-Path "$Tv\config.toml") -and (Get-FileHash "$Tv\config.toml").Hash -ne (Get-FileHash "$RepoTv\config.toml").Hash) {
  Copy-Item "$Tv\config.toml" "$Tv\config.toml.bak-$Stamp"
  Write-Host "  backed up config.toml to config.toml.bak-$Stamp"
}
Copy-Item "$RepoTv\config.toml" $Tv -Force
Copy-Item "$RepoTv\themes\*" "$Tv\themes" -Force
# Channels run in PowerShell here, which has no `ls -la`; eza does the same
(Get-Content "$RepoTv\cable\zoxide.toml" -Raw).Replace("ls -la --color=always '{}'", "eza -la --icons --color=always '{}'") |
  Set-Content "$Tv\cable\zoxide.toml" -NoNewline -Encoding utf8
Write-Host '  copied config, theme, and zoxide channel'
if ((Get-Command tv -ErrorAction SilentlyContinue) -and -not (Test-Path "$Tv\cable\pwsh-history.toml")) {
  # Ctrl+R needs the pwsh-history channel
  tv update-channels | Out-Null
  Write-Host '  downloaded the standard channels'
}

# Codex ----------------------------------------------------------------------

# Codex reads its rules from ~/.codex/AGENTS.md. A file can't be a junction, and the
# repo is on another drive, so it's a copy: rerun this script after the rules change.
$RepoCodex = Join-Path $Dotfiles 'shared\home\.codex\AGENTS.md'
$CodexDir = Join-Path $HOME '.codex'
Write-Host "Codex: $CodexDir\AGENTS.md"
New-Item -ItemType Directory -Path $CodexDir -Force | Out-Null
if ((Test-Path "$CodexDir\AGENTS.md") -and (Get-FileHash "$CodexDir\AGENTS.md").Hash -ne (Get-FileHash $RepoCodex).Hash) {
  Copy-Item "$CodexDir\AGENTS.md" "$CodexDir\AGENTS.md.bak-$Stamp"
  Write-Host "  backed up AGENTS.md to AGENTS.md.bak-$Stamp"
}
Copy-Item $RepoCodex $CodexDir -Force
Write-Host '  copied rules'

# Herdr ----------------------------------------------------------------------

# The Herdr app keeps its files in ~\.config\herdr-app, beside state of its own, so only
# settings.json and the theme are copied (files can't be junctions; rerun this script after
# they change). keys.json is not copied: the Mac's uses cmd-, which Windows has no key for.
# herdr-core (the terminals behind the app) reads %APPDATA%\herdr-core\config.toml on Windows; its
# shell = ["nu"] needs Nushell on PATH.
$RepoHerdr = Join-Path $Dotfiles 'shared\home\.config\herdr-app'
$HerdrDir = Join-Path $HOME '.config\herdr-app'
Write-Host "Herdr: $HerdrDir"
if (Test-Path $HerdrDir) {
  New-Item -ItemType Directory -Path "$HerdrDir\themes" -Force | Out-Null
  foreach ($Rel in 'settings.json', 'themes\gruvbox-dark-hard.json') {
    $Src = Join-Path $RepoHerdr $Rel
    $Dest = Join-Path $HerdrDir $Rel
    if ((Test-Path $Dest) -and (Get-FileHash $Dest).Hash -eq (Get-FileHash $Src).Hash) { Write-Host "  $Rel already matches"; continue }
    if (Test-Path $Dest) { Copy-Item $Dest "$Dest.bak-$Stamp"; Write-Host "  backed up $Rel to $Rel.bak-$Stamp" }
    Copy-Item $Src $Dest -Force
    Write-Host "  copied $Rel"
  }
} else {
  Write-Host '  not installed (open the Herdr app once), skipped'
}
$RepoCore = Join-Path $Dotfiles 'shared\home\.config\herdr-core\config.toml'
$CoreDir = Join-Path $env:APPDATA 'herdr-core'
$CoreDest = Join-Path $CoreDir 'config.toml'
Write-Host "herdr-core: $CoreDest"
New-Item -ItemType Directory -Path $CoreDir -Force | Out-Null
if ((Test-Path $CoreDest) -and (Get-FileHash $CoreDest).Hash -eq (Get-FileHash $RepoCore).Hash) {
  Write-Host '  already matches'
} else {
  if (Test-Path $CoreDest) { Copy-Item $CoreDest "$CoreDest.bak-$Stamp"; Write-Host '  backed up config.toml' }
  Copy-Item $RepoCore $CoreDest -Force
  Write-Host '  copied config.toml'
}

# Claude Code ----------------------------------------------------------------

# Only the shared setup: subagents, settings (plugins, hooks, theme), the ADHD-mode
# switch and the status line. Never the rest of ~/.claude: it holds sign-in, history and
# transcripts. agents\ is a junction, so new agents from the Mac show up after a pull. The
# files are copies (a file can't be a junction): rerun this script after they change.
$RepoClaude = Join-Path $Dotfiles 'shared\home\.claude'
$ClaudeDir = Join-Path $HOME '.claude'
New-Item -ItemType Directory -Path $ClaudeDir -Force | Out-Null
Link-Folder 'Claude Code agents' (Join-Path $ClaudeDir 'agents') (Join-Path $RepoClaude 'agents')
Write-Host "Claude Code: $ClaudeDir"
# settings.json names the token-saving-mods plugin folder by its Mac path (iCloud Drive's
# Downloads). iCloud for Windows doesn't sync that folder, so the copy here points at a local
# copy in ~\token-saving-mods instead. To refresh it from the Mac over Tailscale:
#   scp -r "david@<mac>:Library/Mobile\ Documents/com~apple~CloudDocs/Downloads/token-saving-mods/." ~\token-saving-mods\
$MacMods = '/Users/david/Library/Mobile Documents/com~apple~CloudDocs/Downloads/token-saving-mods'
$WinMods = Join-Path $HOME 'token-saving-mods'
# statusline-command.sh needs jq (jqlang.jq in winget.json).
foreach ($File in 'settings.json', '.i-have-adhd-always', 'statusline-command.sh') {
  $Dest = Join-Path $ClaudeDir $File
  $Src = Join-Path $RepoClaude $File
  $Text = [IO.File]::ReadAllText($Src)
  if ($File -eq 'settings.json') {
    $Text = $Text.Replace($MacMods, $WinMods.Replace('\', '\\'))
    if (-not (Test-Path $WinMods)) { Write-Host "  token-saving-mods not found at $WinMods (copy it from the Mac, see above)" -ForegroundColor Yellow }
    # Keep this PC's own top-level settings that the repo file doesn't have (for example
    # permissions, remoteControlAtStartup, effortLevel), so copying doesn't wipe them.
    if (Test-Path $Dest) {
      $Local = [IO.File]::ReadAllText($Dest) | ConvertFrom-Json
      $Merged = $Text | ConvertFrom-Json
      $Kept = @()
      foreach ($Prop in $Local.PSObject.Properties) {
        if (-not $Merged.PSObject.Properties[$Prop.Name]) {
          $Merged | Add-Member -NotePropertyName $Prop.Name -NotePropertyValue $Prop.Value
          $Kept += $Prop.Name
        }
      }
      if ($Kept) {
        $Text = $Merged | ConvertTo-Json -Depth 20
        Write-Host "  kept this PC's own settings: $($Kept -join ', ')"
      }
    }
  }
  if ((Test-Path $Dest) -and [IO.File]::ReadAllText($Dest) -ne $Text) {
    Copy-Item $Dest "$Dest.bak-$Stamp"
    Write-Host "  backed up $File to $File.bak-$Stamp"
  }
  [IO.File]::WriteAllText($Dest, $Text)
}
Write-Host '  copied settings.json (plugin folder set for Windows), the ADHD-mode switch and the status line'

# Tools ----------------------------------------------------------------------

# Tools the configs above use, with their winget IDs
$Tools = [ordered]@{
  starship      = 'Starship.Starship'
  zoxide        = 'ajeetdsouza.zoxide'
  tv            = 'alexpasmantier.television'
  bat           = 'sharkdp.bat'
  eza           = 'eza-community.eza'
  rg            = 'BurntSushi.ripgrep.MSVC'
  fd            = 'sharkdp.fd'
  dust          = 'bootandy.dust'
  zed           = 'ZedIndustries.Zed'
  wezterm       = 'wez.wezterm'
  hx            = 'Helix.Helix'
  zig           = 'zig.zig'
  'tree-sitter' = 'tree-sitter.tree-sitter-cli'
}
$Missing = $Tools.Keys | Where-Object { -not (Get-Command $_ -ErrorAction SilentlyContinue) }
if ($Missing) {
  Write-Host "`nMissing tools (Neovim's treesitter needs tree-sitter, plus zig as its C compiler):"
  foreach ($Name in $Missing) { Write-Host "  winget install $($Tools[$Name])" }
}

Write-Host "`nDone. Open a new tab to load the new profile."
Write-Host 'PowerToys: Settings > General > Backup & restore > Restore, using windows\powertoys.'
