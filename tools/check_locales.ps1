$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$tocPath = Join-Path $root 'GoodStanding.toc'

if (-not (Test-Path $tocPath)) {
    throw "Missing GoodStanding.toc at $tocPath"
}

$tocLines = Get-Content $tocPath -Encoding UTF8
$luaFiles = $tocLines | ForEach-Object { $_.Trim() } | Where-Object {
    $_ -and -not $_.StartsWith('#') -and $_ -match '\.lua$' -and $_ -notmatch '^Locales[\\/]'
}

# Collect all L["..."] or L['...'] keys used in runtime Lua files
$usedKeys = New-Object 'System.Collections.Generic.HashSet[string]'
foreach ($rel in $luaFiles) {
    $full = Join-Path $root ($rel -replace '/', '\')
    if (-not (Test-Path $full)) { continue }
    $src = Get-Content $full -Raw -Encoding UTF8
    foreach ($m in [regex]::Matches($src, 'L\[(["''])(.*?)\1\]')) {
        [void]$usedKeys.Add($m.Groups[2].Value)
    }
}

$localesDir = Join-Path $root 'Locales'
if (-not (Test-Path $localesDir)) {
    if ($usedKeys.Count -gt 0) {
        Write-Error ("LOCALE CHECK FAILED: " + $usedKeys.Count + " L[...] keys used, but Locales/ directory does not exist.")
        exit 1
    }
    Write-Output "LOCALE CHECK PASSED: No L[...] keys or Locales/ directory yet (0 missing keys)."
    exit 0
}

$localeFiles = Get-ChildItem -Path $localesDir -Filter '*.lua' | Where-Object { $_.Name -ne 'Locales.lua' }
if ($localeFiles.Count -eq 0) {
    Write-Output ("LOCALE CHECK PASSED: Locales/ has no translation tables yet (" + $usedKeys.Count + " keys).")
    exit 0
}

function Get-LocaleMap([string]$filePath) {
    $txt = Get-Content $filePath -Raw -Encoding UTF8
    $map = @{}
    foreach ($m in [regex]::Matches($txt, 'L\[(["''])(.*?)\1\]\s*=\s*(["''])(.*?)\3')) {
        $map[$m.Groups[2].Value] = $m.Groups[4].Value
    }
    return $map
}

function Get-FormatSpecifiers([string]$s) {
    $specs = [regex]::Matches($s, '%(?:\d+\$)?[-+ #0]*\d*(?:\.\d+)?[sdifuxXo]') | ForEach-Object { $_.Value }
    return ($specs -join ',')
}

$baseFile = ($localeFiles | Where-Object { $_.Name -eq 'enUS.lua' } | Select-Object -First 1)
if (-not $baseFile) { $baseFile = $localeFiles[0] }
$baseMap = Get-LocaleMap $baseFile.FullName

$errors = New-Object System.Collections.Generic.List[string]
foreach ($k in $usedKeys) {
    if (-not $baseMap.ContainsKey($k)) {
        $errors.Add("Base locale $($baseFile.Name) missing used key '$k'")
    }
}

foreach ($lf in $localeFiles) {
    if ($lf.FullName -eq $baseFile.FullName) { continue }
    $curMap = Get-LocaleMap $lf.FullName
    foreach ($k in $baseMap.Keys) {
        if (-not $curMap.ContainsKey($k)) {
            $errors.Add("Locales/$($lf.Name): missing key '$k'")
        } elseif ((Get-FormatSpecifiers $baseMap[$k]) -ne (Get-FormatSpecifiers $curMap[$k])) {
            $errors.Add("Locales/$($lf.Name): format specifier mismatch for '$k'")
        }
    }
}

if ($errors.Count -gt 0) {
    Write-Error ("LOCALE CHECK FAILED:`n - " + ($errors -join "`n - "))
    exit 1
}

Write-Output ("LOCALE CHECK PASSED: $($localeFiles.Count) locale file(s), $($baseMap.Count) base keys verified.")
