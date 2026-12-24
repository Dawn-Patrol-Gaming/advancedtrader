<#
.SYNOPSIS
    Copies the addon into the ESO AddOns folder as AddOns\AdvancedTrader, and the LibHistoire stub
    as AddOns\LibHistoire.

.DESCRIPTION
    Mirrors the repo into AddOns\AdvancedTrader, leaving out repo-only folders (docs, scripts, tests,
    .git) and LibHistoireStub. The destination folder is AdvancedTrader's own, so files deleted from
    the repo are deleted there too.

    AdvancedTraderSearches is an addon of its own inside the folder; the game finds it there.

    LibHistoireStub is mirrored into AddOns\LibHistoire only when that folder is missing or already
    holds the stub. If the real LibHistoire is still there it is never overwritten: move it out of
    AddOns first (somewhere outside AddOns, since the game also loads addons in nested folders).
    scripts\Setup.ps1 does that, and everything else a computer needs the first time.

    Saved variables live in ..\SavedVariables and are never touched.
    Adapted from WritCrafter's scripts\Deploy.ps1.
#>
param(
    [string]$AddOns = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Elder Scrolls Online\live\AddOns')
)

$source = Split-Path -Parent $PSScriptRoot
$destination = Join-Path $AddOns 'AdvancedTrader'
$stubSource = Join-Path $source 'LibHistoireStub'
$stubDestination = Join-Path $AddOns 'LibHistoire'

if (-not (Test-Path $AddOns)) {
    throw "AddOns folder not found: $AddOns"
}

# Offline checks first (scripts\check.lua), when LuaJIT is installed: a file that wouldn't load
# in game is never deployed.
$luajit = (Get-Command luajit -ErrorAction SilentlyContinue).Source
if (-not $luajit) {
    $candidate = Join-Path $env:LOCALAPPDATA 'Programs\LuaJIT\bin\luajit.exe'
    if (Test-Path $candidate) { $luajit = $candidate }
}
if ($luajit) {
    Push-Location $source
    try {
        & $luajit scripts\check.lua
        if ($LASTEXITCODE -ne 0) {
            throw "scripts\check.lua found problems; not deployed"
        }
    } finally {
        Pop-Location
    }
} else {
    Write-Host "LuaJIT not found; skipping scripts\check.lua"
}

# scripts\check_lua.py too, when Python is installed. Skips the Microsoft Store stub in
# WindowsApps, which only says "Python was not found".
$python = Get-Command python -All -ErrorAction SilentlyContinue |
    Where-Object { $_.Source -notlike '*\Microsoft\WindowsApps\*' } |
    Select-Object -First 1 -ExpandProperty Source
if (-not $python) {
    $python = Get-ChildItem (Join-Path $env:LOCALAPPDATA 'Programs\Python\Python3*\python.exe') -ErrorAction SilentlyContinue |
        Select-Object -Last 1 -ExpandProperty FullName
}
if ($python) {
    Push-Location $source
    try {
        & $python -I scripts\check_lua.py
        if ($LASTEXITCODE -ne 0) {
            throw "scripts\check_lua.py found problems; not deployed"
        }
    } finally {
        Pop-Location
    }
} else {
    Write-Host "Python not found; skipping scripts\check_lua.py"
}

# The stub, only over nothing or over itself.
$stubManifest = Join-Path $stubDestination 'LibHistoire.addon'
$deployStub = $true
if (Test-Path $stubDestination) {
    $isStub = (Test-Path $stubManifest) -and (Select-String -Path $stubManifest -SimpleMatch 'AdvancedTrader stub' -Quiet)
    if (-not $isStub) {
        $deployStub = $false
        Write-Warning "$stubDestination is the real LibHistoire; not replacing it. Run scripts\Setup.ps1 to move it out of AddOns."
    }
}

robocopy $source $destination /MIR /XD .git .claude docs scripts tests client LibHistoireStub /XF .gitignore .gitattributes *.md /NFL /NDL /NJH /NJS /NP | Out-Null
if ($LASTEXITCODE -ge 8) {
    throw "robocopy failed with exit code $LASTEXITCODE"
}
Write-Host "Deployed to $destination"

if ($deployStub) {
    robocopy $stubSource $stubDestination /MIR /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) {
        throw "robocopy (stub) failed with exit code $LASTEXITCODE"
    }
    Write-Host "Deployed LibHistoire stub to $stubDestination"
}
# robocopy uses 1-7 for success ("files copied" etc.); don't leak that as a failure.
exit 0
