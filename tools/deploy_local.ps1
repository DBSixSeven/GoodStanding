param(
    [string[]]$Targets = @(
        'E:\Games\World of Warcraft\_forever_\Interface\AddOns\GoodStanding',
        'E:\Games\World of Warcraft\_retail_\Interface\AddOns\GoodStanding'
    )
)

$ErrorActionPreference = 'Stop'
$src = Split-Path $PSScriptRoot -Parent

$items = Get-ChildItem -Path $src -Recurse -File | Where-Object {
    $_.FullName -notmatch '\\(\.git|\.github|dist|tools)(\\|$)' -and
    $_.Name -notin @('.gitignore', '.pkgmeta', '.luarc.json', 'README.md')
}

foreach ($target in $Targets) {
    $parentDir = Split-Path $target -Parent
    if (-not (Test-Path $parentDir)) {
        Write-Warning ("Skipping missing AddOns directory: " + $parentDir)
        continue
    }
    if (Test-Path $target) {
        Remove-Item $target -Recurse -Force
    }
    New-Item -ItemType Directory -Path $target | Out-Null

    foreach ($file in $items) {
        $rel = $file.FullName.Substring($src.Length + 1)
        $destFile = Join-Path $target $rel
        $destDir = Split-Path $destFile -Parent
        if (-not (Test-Path $destDir)) {
            New-Item -ItemType Directory -Path $destDir | Out-Null
        }
        Copy-Item $file.FullName $destFile -Force
    }

    $count = (Get-ChildItem -Path $target -Recurse -File).Count
    Write-Output ("DEPLOYED: " + $target + " (" + $count + " files)")
}
