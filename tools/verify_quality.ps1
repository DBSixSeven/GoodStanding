$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$tocPath = Join-Path $root 'GoodStanding.toc'

if (-not (Test-Path $tocPath)) {
    throw "Missing GoodStanding.toc at $tocPath"
}

$tocLines = Get-Content $tocPath -Encoding UTF8
$errors = New-Object System.Collections.Generic.List[string]

# 1. Verify ## Interface and ## Version
$ifaceLine = ($tocLines | Where-Object { $_ -match '^##\s*Interface:\s*(.+)$' } | Select-Object -First 1)
if (-not $ifaceLine) {
    $errors.Add("GoodStanding.toc missing '## Interface:' header")
} elseif ($ifaceLine -notmatch '120200' -or $ifaceLine -notmatch '16001') {
    $errors.Add("GoodStanding.toc '## Interface:' may be outdated: $ifaceLine")
}

$tocVerMatch = [regex]::Match(($tocLines -join "`n"), '(?m)^##\s*Version:\s*(.+)$')
$corePath = Join-Path $root 'Core.lua'
$coreSrc = Get-Content $corePath -Raw -Encoding UTF8
$luaVerMatch = [regex]::Match($coreSrc, 'GS\.VERSION\s*=\s*"([^"]+)"')
if (-not $tocVerMatch.Success -or -not $luaVerMatch.Success) {
    $errors.Add("Missing version in GoodStanding.toc or Core.lua")
} elseif ($tocVerMatch.Groups[1].Value.Trim() -ne $luaVerMatch.Groups[1].Value.Trim()) {
    $errors.Add("Version mismatch: GoodStanding.toc=$($tocVerMatch.Groups[1].Value.Trim()) != Core.lua=$($luaVerMatch.Groups[1].Value.Trim())")
}

# 2. Check every listed .lua file exists and scan for banned patterns
$luaFiles = $tocLines | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') -and $_ -match '\.lua$' }
foreach ($rel in $luaFiles) {
    $full = Join-Path $root ($rel -replace '/', '\')
    if (-not (Test-Path $full)) {
        $errors.Add("TOC entry missing on disk: $rel")
        continue
    }
    $src = Get-Content $full -Raw -Encoding UTF8
    if ($src -match 'InterfaceOptionsCheckButtonTemplate|OptionsSliderTemplate') {
        $errors.Add("${rel}: Deprecated XML template found")
    }
    if ($src -match '\bMouseIsOver\s*\(') {
        $errors.Add("${rel}: Deprecated global MouseIsOver() found (use :IsMouseOver())")
    }
    if ($src -match '(?<!\.)\bIsAddOnLoaded\b') {
        $errors.Add("${rel}: Deprecated global IsAddOnLoaded found (use C_AddOns.IsAddOnLoaded)")
    }
    if ($src -match '\btable\.unpack\b') {
        $errors.Add("${rel}: Lua 5.2+ table.unpack found (use unpack)")
    }
    if ($src -match '\bC_TooltipInfo\b') {
        $errors.Add("${rel}: Forbidden Retail-only C_TooltipInfo found")
    }
    if ($rel -eq 'Tooltip.lua' -and $src -match '_gsLineAdded') {
        $errors.Add("Tooltip.lua: Direct field write _gsLineAdded on GameTooltip (use weak table)")
    }
}

# 3. Run Lua 5.1 block/syntax/anti-abuse verifier if node is available
$verifyJs = Join-Path $PSScriptRoot 'verify_addon.js'
if ((Test-Path $verifyJs) -and (Get-Command node -ErrorAction SilentlyContinue)) {
    & node $verifyJs
    if ($LASTEXITCODE -ne 0) {
        $errors.Add("verify_addon.js failed with exit code $LASTEXITCODE")
    }
}

if ($errors.Count -gt 0) {
    Write-Error ("QUALITY CHECK FAILED:`n - " + ($errors -join "`n - "))
    exit 1
}

Write-Output ("QUALITY PASSED (v" + $tocVerMatch.Groups[1].Value.Trim() + "): " + $luaFiles.Count + " TOC Lua files verified.")
