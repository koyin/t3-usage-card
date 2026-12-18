<#
.SYNOPSIS
  t3-usage-card for Windows: builds T3 Code's web frontend with the usage card for the
  version of the desktop app you have installed, then installs it as a custom frontend.

.DESCRIPTION
  .\install.ps1                       install, or update after a T3 Code update
  .\install.ps1 -Force                rebuild even if already up to date
  .\install.ps1 -AutoUpdate           also rebuild automatically on each new T3 Code version
  .\install.ps1 -RemoveAutoUpdate     stop the automatic rebuilds

  Environment (optional):
    T3_VERSION            T3 Code version to build for (default: the installed app's version)
    T3_APP                T3 Code's install folder (default: Nightly, then Beta, then stable)
    T3_USAGE_CARD_HOME    working folder (default: ~\.t3-usage-card)
    T3CODE_HOME           T3 Code's data folder, if you moved it (default: ~\.t3)
#>
[CmdletBinding()]
param(
  [switch]$Force,
  [switch]$AutoUpdate,
  [switch]$RemoveAutoUpdate,
  # Used by the scheduled task.
  [switch]$Auto,
  [string]$WorkDir
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$vpBins = @("$HOME\.vite-plus\bin")
if ($env:VP_HOME) { $vpBins = @("$env:VP_HOME\bin") + $vpBins }
foreach ($bin in $vpBins) {
  if (Test-Path $bin) { $env:PATH = "$bin;$env:PATH" }
}

$RepoDir = $PSScriptRoot
$Script = $PSCommandPath
$Work = if ($WorkDir) { $WorkDir } elseif ($env:T3_USAGE_CARD_HOME) { $env:T3_USAGE_CARD_HOME } else { Join-Path $HOME '.t3-usage-card' }
$Work = [IO.Path]::GetFullPath($Work)
$Src = Join-Path $Work 'src'            # disposable checkout of T3 Code, managed by this script
$Front = Join-Path $Work 'frontend'     # the folder T3 Code loads
$Web = Join-Path $Src 'apps\web'
$Upstream = if ($env:T3_USAGE_CARD_UPSTREAM) { $env:T3_USAGE_CARD_UPSTREAM } else { 'https://github.com/pingdotgg/t3code.git' }
$Patch = Join-Path $RepoDir 'patches\usage-card.patch'
$I18nKeys = Join-Path $RepoDir 'patches\usage-card-i18n.json'
$I18nFiles = @('apps/web/src/i18n/translations/en.json', 'apps/web/src/i18n/translations/fr.json')
$TaskName = 'T3 usage card update'
$T3Home = if ($env:T3CODE_HOME -and $env:T3CODE_HOME.Trim()) { $env:T3CODE_HOME.Trim() } else { Join-Path $HOME '.t3' }
$T3State = Join-Path $T3Home 'userdata'
$Utf8 = New-Object System.Text.UTF8Encoding($false)
$Version = $null

function Write-LogRaw([string]$Line) {
  try { [IO.File]::AppendAllText((Join-Path $Work 'update.log'), "$Line`r`n", $Utf8) } catch {}
}

function Write-Log([string]$Message) {
  $line = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $Message"
  Write-Host $line
  if ($Auto) { Write-LogRaw $line }
}

# Toasts need Windows PowerShell's WinRT bridge; anywhere else this is a no-op.
function Send-Notification([string]$Text) {
  try {
    $null = [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
    $null = [Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime]
    $xml = New-Object Windows.Data.Xml.Dom.XmlDocument
    $body = [Security.SecurityElement]::Escape($Text)
    $xml.LoadXml("<toast><visual><binding template='ToastGeneric'><text>T3 usage card</text><text>$body</text></binding></visual></toast>")
    $appId = '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe'
    [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($appId).Show(
      [Windows.UI.Notifications.ToastNotification]::new($xml))
  } catch {}
}

# In automatic mode, notify once per version instead of once per retry.
function Stop-WithFailure([string]$Message) {
  Write-Log "FAILED: $Message"
  if ($Auto) {
    $marker = Join-Path $Work ".failed-$(if ($Version) { $Version } else { 'unknown' })"
    if (-not (Test-Path $marker)) {
      Send-Notification $Message
      New-Item -ItemType File -Path $marker -Force | Out-Null
    }
  }
  exit 1
}

# Windows PowerShell turns a native command's stderr into terminating errors under
# ErrorActionPreference=Stop. Run native tools with it relaxed and check the exit code.
function Invoke-Native([scriptblock]$Command, [switch]$Quiet) {
  $saved = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    if ($Quiet) { & $Command *> $null }
    elseif ($Auto) { & $Command 2>&1 | ForEach-Object { Write-LogRaw "$_" } }
    else { & $Command 2>&1 | ForEach-Object { Write-Host "$_" } }
    return ($LASTEXITCODE -eq 0)
  } catch {
    return $false
  } finally {
    $ErrorActionPreference = $saved
  }
}

function Install-UpdateTask {
  New-Item -ItemType Directory -Path $Work -Force | Out-Null
  $agentScript = Join-Path $Work 'install.ps1'
  if ([IO.Path]::GetFullPath($Script) -ne $agentScript) {
    Copy-Item $Script $agentScript -Force
  }
  $workPatches = Join-Path $Work 'patches'
  if ([IO.Path]::GetFullPath((Join-Path $RepoDir 'patches')) -ne $workPatches) {
    if (Test-Path $workPatches) { Remove-Item $workPatches -Recurse -Force }
    Copy-Item (Join-Path $RepoDir 'patches') $workPatches -Recurse
  }

  # conhost --headless keeps a console window from flashing up on every run.
  $powershell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
  $conhost = Join-Path $env:SystemRoot 'System32\conhost.exe'
  $arguments = "--headless `"$powershell`" -NoProfile -NonInteractive -ExecutionPolicy Bypass " +
    "-WindowStyle Hidden -File `"$agentScript`" -Auto -WorkDir `"$Work`""
  $action = New-ScheduledTaskAction -Execute $conhost -Argument $arguments -WorkingDirectory $Work
  # Task Scheduler can't watch a file like launchd does: check at sign-in and every 15 minutes.
  # A run with nothing to do only reads a version file.
  $triggers = @(
    (New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"),
    (New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 15))
  )
  $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
    -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 30) -Priority 7
  $principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited
  Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $triggers -Settings $settings `
    -Principal $principal -Description 'Rebuilds the T3 Code usage card when T3 Code updates.' -Force | Out-Null
  Write-Log "OK Automatic updates on. Log: $(Join-Path $Work 'update.log')"
}

function Remove-UpdateTask {
  Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
  Write-Log 'OK Automatic updates off.'
}

function ConvertTo-JsonText($Value) {
  if ($null -eq $Value) { return 'null' }
  if ($Value -is [string]) {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('"')
    foreach ($c in $Value.ToCharArray()) {
      $code = [int]$c
      if ($c -eq [char]'"') { [void]$sb.Append('\"') }
      elseif ($c -eq [char]'\') { [void]$sb.Append('\\') }
      elseif ($code -lt 0x20) { [void]$sb.Append(('\u{0:x4}' -f $code)) }
      else { [void]$sb.Append($c) }
    }
    [void]$sb.Append('"')
    return $sb.ToString()
  }
  if ($Value -is [bool]) { return $(if ($Value) { 'true' } else { 'false' }) }
  if ($Value -is [System.Collections.IList]) {
    return '[' + ((@($Value) | ForEach-Object { ConvertTo-JsonText $_ }) -join ', ') + ']'
  }
  if ($Value -is [ValueType]) { return [string]$Value }
  $pairs = $Value.PSObject.Properties | ForEach-Object { "$(ConvertTo-JsonText $_.Name): $(ConvertTo-JsonText $_.Value)" }
  return '{' + (@($pairs) -join ', ') + '}'
}

# Appends the card's keys to T3 Code's flat translation files, keeping their formatting.
function Add-Translations {
  $keys = [IO.File]::ReadAllText($I18nKeys, $Utf8) | ConvertFrom-Json
  foreach ($locale in $keys.PSObject.Properties) {
    $path = Join-Path $Src "apps\web\src\i18n\translations\$($locale.Name).json"
    $raw = [IO.File]::ReadAllText($path, $Utf8).TrimEnd()
    $existing = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($m in [regex]::Matches($raw, '(?m)^  "((?:[^"\\]|\\.)*)"\s*:')) {
      [void]$existing.Add($m.Groups[1].Value)
    }
    $lines = @()
    foreach ($entry in $locale.Value.PSObject.Properties) {
      if (-not $existing.Contains($entry.Name)) {
        $lines += "  $(ConvertTo-JsonText $entry.Name): $(ConvertTo-JsonText $entry.Value)"
      }
    }
    if ($lines.Count -eq 0) { continue }
    if (-not $raw.EndsWith('}')) { throw "Unexpected end of $path" }
    $raw = $raw.Substring(0, $raw.Length - 1).TrimEnd() + ",`n" + ($lines -join ",`n") + "`n}`n"
    [IO.File]::WriteAllText($path, $raw, $Utf8)
  }
}

# robocopy: exit codes below 8 mean success.
function Copy-Tree([string]$From, [string]$To, [string[]]$Options) {
  $saved = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try { & robocopy $From $To @Options /NFL /NDL /NJH /NJS /NP *> $null } finally { $ErrorActionPreference = $saved }
  if ($LASTEXITCODE -ge 8) { Stop-WithFailure "Couldn't copy the build into $To." }
}

# Reads "version" from package.json inside resources\app.asar.
# asar layout: 4-byte pickle size, 4-byte header size, 4-byte payload size, 4-byte JSON length, JSON.
function Get-AsarVersion([string]$Folder) {
  $asar = Join-Path $Folder 'resources\app.asar'
  if (-not (Test-Path $asar)) { return $null }
  try {
    $stream = [IO.File]::OpenRead($asar)
    try {
      $reader = New-Object IO.BinaryReader($stream)
      [void]$reader.ReadUInt32()
      $headerSize = $reader.ReadUInt32()
      [void]$reader.ReadUInt32()
      $jsonLength = $reader.ReadUInt32()
      $header = $Utf8.GetString($reader.ReadBytes([int]$jsonLength)) | ConvertFrom-Json
      $entry = $header.files.'package.json'
      if (-not $entry -or -not $entry.offset) { return $null }
      [void]$stream.Seek(8 + [long]$headerSize + [long]$entry.offset, 'Begin')
      $package = $Utf8.GetString($reader.ReadBytes([int]$entry.size)) | ConvertFrom-Json
      return $package.version
    } finally { $stream.Dispose() }
  } catch { return $null }
}

# The NSIS installer registers T3 Code under Uninstall with its full version (nightly suffix included).
function Find-T3App {
  if ($env:T3_APP) {
    return [pscustomobject]@{ Folder = $env:T3_APP; Version = $null }
  }
  $roots = @(
    'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall',
    'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall',
    'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'
  )
  $found = foreach ($root in $roots) {
    Get-ChildItem $root -ErrorAction SilentlyContinue | ForEach-Object {
      $p = Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue
      if ($p -and $p.PSObject.Properties['DisplayName'] -and $p.DisplayName -like 'T3 Code*') {
        $folder = if ($p.PSObject.Properties['InstallLocation']) { $p.InstallLocation } else { $null }
        $ver = if ($p.PSObject.Properties['DisplayVersion']) { $p.DisplayVersion } else { $null }
        $rank = if ($p.DisplayName -like '*(Nightly)*') { 0 } elseif ($p.DisplayName -like '*(Beta)*') { 1 } else { 2 }
        [pscustomobject]@{ Folder = $folder; Version = $ver; Rank = $rank }
      }
    }
  }
  if (-not $found) {
    # No registry entry: look in the default per-user install location.
    $found = Get-ChildItem (Join-Path $env:LOCALAPPDATA 'Programs') -Directory -Filter 'T3 Code*' -ErrorAction SilentlyContinue |
      ForEach-Object {
        $rank = if ($_.Name -like '*(Nightly)*') { 0 } elseif ($_.Name -like '*(Beta)*') { 1 } else { 2 }
        [pscustomobject]@{ Folder = $_.FullName; Version = $null; Rank = $rank }
      }
  }
  return @($found) | Sort-Object Rank | Select-Object -First 1
}

if ($RemoveAutoUpdate) { Remove-UpdateTask; exit 0 }

$Version = if ($env:T3_VERSION) { $env:T3_VERSION.Trim() } else { $null }
if (-not $Version) {
  $app = Find-T3App
  if ($app) {
    $Version = $app.Version
    if (-not $Version -and $app.Folder) { $Version = Get-AsarVersion $app.Folder }
  }
}
if (-not $Version) {
  # Older T3 Code builds wrote this; current ones don't, so it can be stale.
  $marker = Join-Path $T3State 'desktop-last-started-version'
  if (Test-Path $marker) { $Version = ([IO.File]::ReadAllText($marker)).Trim() }
}
if (-not $Version) { Stop-WithFailure "Can't find the installed T3 Code version. Set T3_APP to its install folder, or T3_VERSION." }
$Tag = "v$Version"

New-Item -ItemType Directory -Path $Work -Force | Out-Null
$versionFile = Join-Path $Work 'version'
$Current = if (Test-Path $versionFile) { ([IO.File]::ReadAllText($versionFile)).Trim() } else { '' }
if ($Current -eq $Version -and (Test-Path (Join-Path $Front 'index.html')) -and -not $Force) {
  # The scheduled task runs often; stay quiet when there's nothing to do.
  if (-not $Auto) { Write-Log "Already up to date for T3 Code $Version." }
  if ($AutoUpdate) { Install-UpdateTask }
  exit 0
}

if (-not (Get-Command vp -ErrorAction SilentlyContinue)) {
  Stop-WithFailure 'Vite+ (vp) is missing. Install it with: irm https://vite.plus/ps1 | iex'
}
if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
  Stop-WithFailure 'git is missing. Install it with: winget install --id Git.Git -e'
}

$Lock = Join-Path $Work '.running'
if (Test-Path $Lock) {
  # A run that was killed leaves its lock behind; builds never take two hours.
  if ((Get-Item $Lock).LastWriteTime -lt (Get-Date).AddHours(-2)) {
    Remove-Item $Lock -Recurse -Force
  } else {
    Write-Log 'Another update is already running.'; exit 0
  }
}
New-Item -ItemType Directory -Path $Lock | Out-Null

try {
  Write-Log "-> T3 Code $Version (card currently built for: $(if ($Current) { $Current } else { 'none' }))"

  if (-not (Test-Path (Join-Path $Src '.git'))) {
    Invoke-Native -Quiet { git init -q $Src } | Out-Null
    Invoke-Native -Quiet { git -C $Src remote add origin $Upstream } | Out-Null
  }
  # Keep the release's LF endings so the patch applies, and allow node_modules' deep paths.
  Invoke-Native -Quiet { git -C $Src config core.autocrlf false } | Out-Null
  Invoke-Native -Quiet { git -C $Src config core.longpaths true } | Out-Null

  # Only the release itself is downloaded (no history).
  # A nightly's tag can appear a little after the app update: the scheduled run retries quietly.
  Write-Log "-> Downloading T3 Code $Version's source"
  if (-not (Invoke-Native -Quiet { git -C $Src fetch -q --depth 1 origin tag $Tag })) {
    if ($Auto) { Write-Log "Tag $Tag isn't published yet, will retry later."; exit 0 }
    Stop-WithFailure "No release tag $Tag in T3 Code's repository (local or preview build?)."
  }

  # The patch may have been checked out with CRLF endings: apply an LF copy.
  $lfPatch = Join-Path $Work 'usage-card.lf.patch'
  [IO.File]::WriteAllText($lfPatch, ([IO.File]::ReadAllText($Patch, $Utf8) -replace "`r`n", "`n"), $Utf8)

  # $Src belongs to this script: start each build from a clean copy of the release.
  Invoke-Native -Quiet { git -C $Src checkout -q -f --detach $Tag } | Out-Null
  Invoke-Native -Quiet { git -C $Src clean -q -fd } | Out-Null
  if (-not (Invoke-Native -Quiet { git -C $Src apply --3way $lfPatch })) {
    Invoke-Native -Quiet { git -C $Src checkout -q -f --detach $Tag } | Out-Null
    Invoke-Native -Quiet { git -C $Src clean -q -fd } | Out-Null
    Stop-WithFailure "The card doesn't apply cleanly to T3 Code $Version yet. Your current frontend is unchanged."
  }
  Invoke-Native -Quiet { git -C $Src add -A } | Out-Null
  Invoke-Native -Quiet {
    git -C $Src -c user.name=t3-usage-card -c user.email=t3-usage-card@localhost `
      commit -q --no-verify -m "Usage card for $Version"
  } | Out-Null

  Push-Location $Src
  try {
    Write-Log '-> Installing dependencies'
    if (-not (Invoke-Native {
          vp i --filter '@t3tools/web...' --filter '@t3tools/monorepo' --filter '@t3tools/oxlint-plugin-t3code'
        })) { Stop-WithFailure "Dependency install failed for $Version." }

    Write-Log '-> Adding translations'
    try { Add-Translations } catch { Stop-WithFailure "Couldn't add the card's translations: $($_.Exception.Message)" }

    Write-Log '-> Checking the card against this version'
    if (-not (Invoke-Native {
          vp exec effect-tsgo vp check apps/web/src/components/sidebar/SidebarUsageCard.tsx apps/web/src/components/sidebar/SidebarChrome.tsx
        })) { Stop-WithFailure "Checks fail on T3 Code $Version. Your current frontend is unchanged." }
  } finally { Pop-Location }

  Write-Log '-> Building'
  Push-Location $Web
  try {
    if (-not (Invoke-Native -Quiet { vp build })) {
      Stop-WithFailure "Build failed on T3 Code $Version. Your current frontend is unchanged."
    }
  } finally { Pop-Location }

  Write-Log '-> Installing (T3 Code reloads its window)'
  $dist = Join-Path $Web 'dist'
  if (Test-Path (Join-Path $Front 'index.html')) {
    $previous = Join-Path $Work 'frontend.previous'
    if (Test-Path $previous) { Remove-Item $previous -Recurse -Force }
    Copy-Item $Front $previous -Recurse
  }
  New-Item -ItemType Directory -Path $Front -Force | Out-Null
  # Assets first, index.html last: T3 Code reloads when index.html changes. Then drop stale files.
  Copy-Tree $dist $Front @('/E', '/XF', 'index.html')
  Copy-Item (Join-Path $dist 'index.html') (Join-Path $Front 'index.html') -Force
  Copy-Tree $dist $Front @('/MIR')
  [IO.File]::WriteAllText($versionFile, "$Version`n", $Utf8)
  Get-ChildItem $Work -Filter '.failed-*' -Force -ErrorAction SilentlyContinue | Remove-Item -Force
  Write-Log "OK Usage card installed for T3 Code $Version"
  if ($Auto) { Send-Notification "Usage card updated for T3 Code $Version." }
} finally {
  if (Test-Path (Join-Path $Src '.git')) {
    Invoke-Native -Quiet { git -C $Src checkout -q -- @I18nFiles } | Out-Null
  }
  Remove-Item $Lock -Recurse -Force -ErrorAction SilentlyContinue
}

if ($AutoUpdate) { Install-UpdateTask }

$configured = $false
try {
  $settings = [IO.File]::ReadAllText((Join-Path $T3State 'desktop-settings.json'), $Utf8) | ConvertFrom-Json
  $dir = $settings.customFrontend.directory
  if ($dir) { $configured = ([IO.Path]::GetFullPath($dir).TrimEnd('\') -ieq $Front.TrimEnd('\')) }
} catch {}
if (-not $configured -and -not $Auto) {
  Write-Host @"

Last step, once: in T3 Code, open the command palette (Ctrl+K), choose
Custom frontend > Configure..., paste this folder and choose Trust and Use:

  $Front

"@
}
exit 0
