<#
.SYNOPSIS
    Sets up AdvancedTrader on a computer: moves the addons it replaces out of AddOns, deploys
    the addon and builds the client.

.DESCRIPTION
    Can be run again at any time; what is done already is left alone.

    1. Master Merchant (with its data addons), the real LibHistoire and AwesomeGuildStore are moved to
       AddOns_backup beside AddOns. Nothing is deleted, and saved variables are never changed. To go
       back, close the game and move the folder back into AddOns.
    2. scripts\Deploy.ps1 copies the addon and the LibHistoire stub. If that fails, the moved addons
       are put back.
    3. The client is built when Delphi is installed.

    AwesomeGuildStore's saved searches and last prices are not taken over this way. For that, log in once
    with both addons on before running this.

    Get the newest version from GitHub first; this script doesn't.

.PARAMETER AddOns
    Another AddOns folder than the one in Documents. The game may then be running.

.PARAMETER SkipClient
    Don't build the client.
#>
param(
    [string]$AddOns = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Elder Scrolls Online\live\AddOns'),
    [switch]$SkipClient
)

$ErrorActionPreference = 'Stop'

# LibGuildStore and the data addons come inside MasterMerchant, but older versions had them beside it.
$REPLACED = 'MasterMerchant', 'LibGuildStore', 'GS??Data', 'MM??Data', 'AwesomeGuildStore'
$DELPHI = 'C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat' # as in client\build.cmd

$repository = Split-Path -Parent $PSScriptRoot
if (-not (Test-Path -LiteralPath $AddOns)) {
    throw "AddOns folder not found: $AddOns"
}
$AddOns = (Resolve-Path -LiteralPath $AddOns).ProviderPath.TrimEnd('\')
$live = Split-Path -Parent $AddOns
$backup = Join-Path $live 'AddOns_backup' # not inside AddOns: the game loads addons in nested folders too

# The game writes saved variables when it closes, and only looks for new addons when it starts.
if (-not $PSBoundParameters.ContainsKey('AddOns') -and (Get-Process eso64 -ErrorAction SilentlyContinue)) {
    throw 'The game is running. Close it, then run this again.'
}

$moved = New-Object System.Collections.ArrayList

function Move-ToBackup([System.IO.DirectoryInfo]$Folder) {
    New-Item -ItemType Directory -Force $backup | Out-Null
    $target = Join-Path $backup $Folder.Name
    if (Test-Path -LiteralPath $target) {
        $target = '{0}_{1:yyyy-MM-dd_HHmmss}' -f $target, (Get-Date)
    }
    $from = $Folder.FullName
    Move-Item -LiteralPath $from -Destination $target
    [void]$moved.Add([pscustomobject]@{ Name = $Folder.Name; From = $from; To = $target })
}

function Test-Stub([string]$Folder) {
    $manifest = Join-Path $Folder 'LibHistoire.addon'
    (Test-Path -LiteralPath $manifest) -and
        [bool](Select-String -LiteralPath $manifest -SimpleMatch 'AdvancedTrader stub' -Quiet)
}

# Manifests are named after their folder.
function Get-Manifest([string]$Folder) {
    Get-ChildItem -LiteralPath $Folder -Recurse -File |
        Where-Object { $_.Extension -in '.txt', '.addon' -and $_.BaseName -eq $_.Directory.Name }
}

# 1 and 2. Everything is moved before deploying, because the stub needs LibHistoire's place.
try {
    foreach ($pattern in $REPLACED) {
        Get-ChildItem -Path $AddOns -Directory -Filter $pattern | ForEach-Object { Move-ToBackup $_ }
    }
    $histoire = Join-Path $AddOns 'LibHistoire'
    if ((Test-Path -LiteralPath $histoire) -and -not (Test-Stub $histoire)) {
        Move-ToBackup (Get-Item -LiteralPath $histoire)
    }

    & (Join-Path $PSScriptRoot 'Deploy.ps1') -AddOns $AddOns
} catch {
    $reason = $_
    foreach ($item in $moved) {
        if (-not (Test-Path -LiteralPath $item.From)) {
            Move-Item -LiteralPath $item.To -Destination $item.From
        }
    }
    Write-Warning 'Not set up. The addons that were moved are back in AddOns.'
    throw $reason
}
foreach ($item in $moved) {
    Write-Host "Moved $($item.Name) to $($item.To)"
}

# Addons left behind that need something in the moved folders. The stub counts as LibHistoire.
$present = @{}
$manifests = @(Get-Manifest $AddOns)
foreach ($manifest in $manifests) { $present[$manifest.BaseName] = $true }
$gone = @{}
foreach ($item in $moved) {
    foreach ($manifest in Get-Manifest $item.To) {
        if (-not $present[$manifest.BaseName]) { $gone[$manifest.BaseName] = $item.Name }
    }
}
foreach ($manifest in $manifests) {
    foreach ($line in Select-String -LiteralPath $manifest.FullName -Pattern '^##\s*DependsOn:(.*)') {
        foreach ($need in $line.Matches[0].Groups[1].Value.Trim() -split '\s+') {
            $name = $need -replace '[<>=].*$', ''
            if ($name -and $gone[$name]) {
                Write-Warning "$($manifest.BaseName) needs $name, which was in $($gone[$name]); the game won't load it now."
            }
        }
    }
}

# 3. build.cmd also runs the client's tests.
$client = Join-Path $repository 'client\Win64\Release\bin\atclient.exe'
$isClientReady = $false
if ($SkipClient) {
    Write-Host 'Client not built (-SkipClient)'
} elseif (-not (Test-Path -LiteralPath $DELPHI)) {
    Write-Warning 'Delphi 13 not found; the client was not built.'
} elseif (Get-Process atclient -ErrorAction SilentlyContinue) {
    Write-Warning 'The client is running, so it was not built. Exit it from its tray icon and run this again.'
} else {
    Write-Host 'Building the client...'
    & $env:ComSpec /c "`"$(Join-Path $repository 'client\build.cmd')`"" | Out-Host
    if ($LASTEXITCODE -eq 0) {
        $isClientReady = $true
    } else {
        Write-Warning 'The client could not be built; see the messages above. The addon itself is set up.'
    }
}

Write-Host ''
Write-Host 'The addon is set up. Next:'
if ($isClientReady) { Write-Host "- Start the client: $client" }
Write-Host '- Start the game and log in.'
Write-Host "- In Minion, don't install or update Master Merchant, LibHistoire or AwesomeGuildStore."
exit 0
