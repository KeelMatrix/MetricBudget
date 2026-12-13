[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Assert-SdkResolution {
    param([string[]] $Lines, [int] $ExitCode = 0, [string] $ExpectedError)

    # Substitute only the CLI boundary. The validator still reads the repository's global.json.
    function dotnet {
        if ($args.Count -ne 1 -or $args[0] -ne '--version') { throw 'Expected dotnet --version.' }
        Set-Variable -Scope 1 -Name LASTEXITCODE -Value $ExitCode
        $Lines
    }

    try {
        $output = @(& "$PSScriptRoot/../validate-sdk.ps1")
    }
    catch {
        if ($ExpectedError -and $_.Exception.Message -like "*$ExpectedError*") { return }
        throw
    }
    if ($ExpectedError -or $output -notcontains 'SDK_VERSION_CHECK=PASS') {
        throw "Unexpected SDK result for '$($Lines -join ', ')' (exit $ExitCode). Expected error '$ExpectedError'."
    }
}

foreach ($version in '10.0.401', '10.0.402', '10.0.405', '10.0.499') {
    Assert-SdkResolution $version
}
foreach ($version in '10.0.400', '10.0.399', '10.0.500', '10.1.405', '9.0.405', '11.0.405') {
    Assert-SdkResolution $version -ExpectedError 'outside the global.json policy'
}
Assert-SdkResolution '10.0.405' -ExitCode 17 -ExpectedError 'dotnet --version failed'
Assert-SdkResolution @() -ExitCode 1 -ExpectedError 'dotnet --version failed'
foreach ($version in '10.0.405.0', '10.0.405-preview.1', '10.0.405+build', '10.0', '10.0.x',
    '10.0.0405', ' 10.0.405', '10.0.405 ', '', ' ') {
    Assert-SdkResolution $version -ExpectedError 'one stable SDK version'
}
Assert-SdkResolution @() -ExpectedError 'one stable SDK version'
Assert-SdkResolution @('10.0.405', '10.0.405') -ExpectedError 'one stable SDK version'

function Assert-SdkGate([string] $Workflow, [string] $Job) {
    # Check the named job only. Both release triggers enter validate before publish is eligible.
    $yaml = Get-Content -Raw -LiteralPath "$PSScriptRoot/../../.github/workflows/$Workflow.yml"
    $body = [regex]::Match($yaml, "(?ms)^  $Job\s*:\s*\r?\n.*?(?=^  \S|\z)").Value
    $steps = $body -csplit '(?m)^      - '
    $setup = @($steps -cmatch '(?m)^        uses: actions/setup-dotnet@')
    $gate = @($steps -cmatch '(?m)^        run: \./scripts/validate-sdk\.ps1\s*$')
    $restore = @($steps -cmatch '(?m)^        run: dotnet restore ')
    if ($setup.Count -ne 1 -or $gate.Count -ne 1 -or $restore.Count -ne 1 -or
        $setup[0] -cnotmatch '(?m)^          global-json-file: global\.json\s*$' -or
        $gate[0] -cnotmatch '(?m)^        shell: pwsh\s*$' -or
        $gate[0] -match '(?m)^\s*if:' -or $body -match '(?m)^\s*continue-on-error:|dotnet\s+--version' -or
        $steps.IndexOf($setup[0]) -ge $steps.IndexOf($gate[0]) -or
        $steps.IndexOf($gate[0]) -ge $steps.IndexOf($restore[0])) {
        throw "$Workflow.yml must run the shared SDK check unconditionally between setup and restore in $Job."
    }
}

Assert-SdkGate 'ci' 'verify'
Assert-SdkGate 'release' 'validate'
Write-Output 'SDK_VALIDATION_TEST=PASS workflows=ci,release'
