[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

# Run the resolver where the repository's global.json applies.
Push-Location -LiteralPath (Join-Path $PSScriptRoot '..')
try {
    $sdk = (Get-Content -LiteralPath global.json -Raw | ConvertFrom-Json).sdk
    $resolved = & dotnet --version
    if ($LASTEXITCODE -ne 0) { throw "dotnet --version failed with exit code $LASTEXITCODE." }
}
finally {
    Pop-Location
}

# Version accepts extra components and whitespace. Require a single stable SDK version (x.y.znn).
$stableVersion = '\A[1-9][0-9]*\.(?:0|[1-9][0-9]*)\.[1-9][0-9]{2}\z'
if ($sdk.version -isnot [string] -or $sdk.version -notmatch $stableVersion -or
    $sdk.allowPrerelease -isnot [bool] -or $sdk.allowPrerelease -or $sdk.rollForward -isnot [string]) {
    throw 'global.json must define a stable SDK version, a rollForward policy and allowPrerelease=false.'
}
if ($resolved -isnot [string] -or $resolved -notmatch $stableVersion) {
    throw 'Expected dotnet --version to print one stable SDK version.'
}

Write-Output "Resolved .NET SDK: $resolved"
Write-Output "global.json SDK pin: $($sdk.version)"
$floor = [version]$sdk.version
$actual = [version]$resolved
$compatible = switch ($sdk.rollForward) {
    'disable' { $actual -eq $floor }
    'latestPatch' {
        $actual.Major -eq $floor.Major -and $actual.Minor -eq $floor.Minor -and
            [Math]::Floor($actual.Build / 100) -eq [Math]::Floor($floor.Build / 100) -and
            $actual -ge $floor
    }
    default { throw "Unsupported global.json SDK rollForward policy '$($sdk.rollForward)'." }
}
if (-not $compatible) {
    throw "Resolved .NET SDK '$resolved' is outside the global.json policy ($floor, $($sdk.rollForward))."
}
Write-Output 'SDK_VERSION_CHECK=PASS'
