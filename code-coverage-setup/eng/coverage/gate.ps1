<#
.SYNOPSIS
  Step 5: verify guardrails, build, flakiness, coverage vs baseline, optional mutation score.
  Writes artifacts/coverage/gate-result.json and exits 1 on failure.
#>
param(
    [string]$Target,
    [string]$Class,              # fully qualified production class that must improve
    [string]$TestClassFilter,    # e.g. OrderServiceTests
    [int]$Repeat = 3,
    [switch]$Mutation,
    [int]$MutationBreakAt = 60,
    [string]$BaseBranch = 'main'
)
. "$PSScriptRoot/common.ps1"
$sln = Resolve-Solution $Target
$failures = [System.Collections.Generic.List[string]]::new()
$testPattern = '^' + [regex]::Escape($TestRoot) + '/'

# 1. Only test code may change
$untracked = @(git ls-files --others --exclude-standard)
$tracked   = @(git diff --name-only HEAD)
$changed   = @($tracked + $untracked | Where-Object { $_ -and $_ -notlike 'artifacts/*' })
$nonTest   = @($changed | Where-Object { $_ -notmatch $testPattern })
if ($nonTest) { $failures.Add("Non-test files changed: $($nonTest -join ', ')") }

# 2. No removed, skipped or fake tests
$diff    = @(git diff HEAD)
$added   = @($diff | Where-Object { $_ -match '^\+[^+]' })
$removed = @($diff | Where-Object { $_ -match '^-[^-]' })
if (@($removed | Where-Object { $_ -match '\[(Fact|Theory)\b' })) {
    $failures.Add('Existing [Fact]/[Theory] lines were removed or modified')
}
$newCs   = @($untracked | Where-Object { $_ -like '*.cs' -and $_ -match $testPattern })
$newText = @($added)
if ($newCs) { $newText += @(Select-String -Path $newCs -Pattern '.*' | ForEach-Object Line) }
if (@($newText | Where-Object { $_ -match 'Skip\s*=' }))            { $failures.Add('Skipped tests added (Skip =)') }
if (@($newText | Where-Object { $_ -match 'Assert\.True\(\s*true\s*\)' })) { $failures.Add('Tautological assertion added (Assert.True(true))') }

# 3. Build
dotnet build $sln --nologo -v q
if ($LASTEXITCODE) {
    $failures.Add('Build failed')
}
else {
    # 4. Flakiness: run new tests several times
    if ($TestClassFilter) {
        for ($i = 1; $i -le $Repeat; $i++) {
            & "$PSScriptRoot/run-tests.ps1" -Target $sln -Filter $TestClassFilter -NoBuild | Out-Host
            if ($LASTEXITCODE) { $failures.Add("'$TestClassFilter' failed on run $i of $Repeat (failing or flaky)"); break }
        }
    }

    # 5. Full suite + coverage vs baseline
    $baselineFile = Join-Path $OutDir 'baseline.json'
    if (-not (Test-Path $baselineFile)) {
        $failures.Add('No baseline.json. Run coverage.ps1 -SaveBaseline on a clean tree first.')
    }
    else {
        try { & "$PSScriptRoot/coverage.ps1" -Target $sln | Out-Host } catch { $failures.Add("Coverage run failed: $_") }
        $nowFile = Join-Path $OutDir 'gaps.json'
        $now  = Get-Content $nowFile -Raw | ConvertFrom-Json
        $base = Get-Content $baselineFile -Raw | ConvertFrom-Json

        if (-not $now.testsPassed) { $failures.Add('Full test suite is failing') }
        if ($now.lineRate -lt $base.lineRate) {
            $failures.Add("Overall line coverage dropped: $($base.lineRate) -> $($now.lineRate)")
        }
        if ($Class) {
            $b = $base.classes | Where-Object name -eq $Class | Select-Object -First 1
            $n = $now.classes  | Where-Object name -eq $Class | Select-Object -First 1
            if (-not $n) { $failures.Add("Class $Class not found in coverage report") }
            elseif ($b -and $n.lineRate -le $b.lineRate -and $n.lineRate -lt 1) {
                $failures.Add("$Class coverage did not improve ($($b.lineRate) -> $($n.lineRate))")
            }
        }
    }

    # 6. Mutation testing on changed code only (slow, so use for final check)
    if ($Mutation) {
        Push-Location (Split-Path $sln -Parent)
        try { dotnet stryker --solution (Split-Path $sln -Leaf) "--since:$BaseBranch" --break-at $MutationBreakAt }
        finally { Pop-Location }
        if ($LASTEXITCODE) { $failures.Add("Mutation score below $MutationBreakAt (or Stryker failed)") }
    }
}

$result = [pscustomobject]@{
    passed   = ($failures.Count -eq 0)
    class    = $Class
    failures = @($failures)
}
$result | ConvertTo-Json -Depth 4 | Tee-Object -FilePath (Join-Path $OutDir 'gate-result.json')
if ($failures.Count) { exit 1 }
exit 0