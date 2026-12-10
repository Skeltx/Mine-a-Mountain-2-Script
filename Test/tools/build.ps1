param(
    [string]$Version = '',
    [switch]$SkipCompile
)

$ErrorActionPreference = 'Stop'

# Repo layout: <repo>\Test\MaM2.lua  ->  <repo>\MaM2 vX.Y.lua
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$source = Join-Path $repo 'Test\MaM2.lua'

if (-not (Test-Path -LiteralPath $source)) { throw "source not found: $source" }

if (-not $Version) {
    $head = Get-Content -LiteralPath $source -TotalCount 8 -Encoding UTF8
    foreach ($line in $head) {
        if ($line -match 'v\d+\.\d+') {
            $Version = $Matches[0]
            break
        }
    }
}
if (-not $Version) { throw "version not found in the source header; pass -Version v0.2" }
if ($Version -notmatch '^v\d+\.\d+$') { throw "bad version: $Version" }

if (-not $SkipCompile) {
    $luau = 'C:\Users\bolte\AppData\Local\Temp\opencode\luau\luau-compile.exe'
    if (Test-Path -LiteralPath $luau) {
        & $luau --binary $source > $null
        if ($LASTEXITCODE -ne 0) { throw "luau syntax check failed (exit $LASTEXITCODE)" }
        Write-Output 'syntax: OK'
    } else {
        Write-Output "syntax: skipped (luau-compile not found at $luau)"
    }
}

$target = Join-Path $repo ("MaM2 " + $Version + ".lua")
Copy-Item -LiteralPath $source -Destination $target -Force

$lines = (Get-Content -LiteralPath $target).Count
Write-Output ("built: " + $target + " (" + $lines + " lines)")
