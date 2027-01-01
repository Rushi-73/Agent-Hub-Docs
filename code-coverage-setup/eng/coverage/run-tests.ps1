<#
.SYNOPSIS
  Build + run tests, optionally filtered. Used by the writer agent and the gate.
.EXAMPLE
  pwsh -NoProfile -File eng/coverage/run-tests.ps1 -Filter OrderServiceTests
#>
param(
    [string]$Target,
    [string]$Filter,
    [switch]$NoBuild
)
. "$PSScriptRoot/common.ps1"
$sln = Resolve-Solution $Target

if (-not $NoBuild) {
    dotnet build $sln --nologo -v q
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
}

$testArgs = @('test', $sln, '--no-build', '--nologo')
if ($Filter) { $testArgs += @('--filter', "FullyQualifiedName~$Filter") }
& dotnet @testArgs
exit $LASTEXITCODE