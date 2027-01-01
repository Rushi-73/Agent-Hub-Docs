<#
.SYNOPSIS
  Steps 1+2: run all tests with coverage, merge reports, rank classes by priority.
.OUTPUTS
  artifacts/coverage/gaps.json      overall + per-class coverage
  artifacts/coverage/targets.json   top classes to test, with uncovered lines/branches
  artifacts/coverage/baseline.json  (only with -SaveBaseline)
  artifacts/coverage/merged/index.html
#>
param(
    [string]$Target,
    [int]$Top = 20,
    [int]$ChurnDays = 90,
    [switch]$SaveBaseline
)
. "$PSScriptRoot/common.ps1"
$sln    = Resolve-Solution $Target
$raw    = Join-Path $OutDir 'raw'
$merged = Join-Path $OutDir 'merged'
Remove-Item $raw, $merged -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $OutDir | Out-Null

Write-Host "Running tests with coverage: $sln"
dotnet test $sln --nologo --collect:"XPlat Code Coverage" `
    --settings "$PSScriptRoot/coverlet.runsettings" --results-directory $raw
$testExit = $LASTEXITCODE

$reports = @(Get-ChildItem $raw -Recurse -Filter coverage.cobertura.xml -ErrorAction SilentlyContinue)
if (-not $reports) {
    throw 'No coverage files produced. Check that every test project references coverlet.collector and that global.json does not switch dotnet test to Microsoft.Testing.Platform.'
}

dotnet tool run reportgenerator "-reports:$($reports.FullName -join ';')" "-targetdir:$merged" "-reporttypes:Cobertura;Html"
if ($LASTEXITCODE) { throw 'ReportGenerator failed' }
[xml]$cob = Get-Content (Join-Path $merged 'Cobertura.xml')

# --- Churn: commits per file in the last N days
$churn = @{}
git log --since="$ChurnDays days ago" --name-only --pretty=format: |
    Where-Object { $_ } | ForEach-Object { $churn[$_] = [int]$churn[$_] + 1 }

# --- Critical path patterns (2x priority)
$critical = @()
$criticalFile = Join-Path $PSScriptRoot 'critical.txt'
if (Test-Path $criticalFile) {
    $critical = @(Get-Content $criticalFile | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') })
}

# --- Path normalisation
$sources = @($cob.SelectNodes('/coverage/sources/source') | ForEach-Object { $_.InnerText })
function Get-RelPath([string]$f) {
    $f = $f.Replace('\', '/')
    if (-not [IO.Path]::IsPathRooted($f)) {
        foreach ($s in $sources) {
            $p = Join-Path $s $f
            if (Test-Path $p) { $f = $p.Replace('\', '/'); break }
        }
    }
    if ($f.StartsWith($RepoRoot, [StringComparison]::OrdinalIgnoreCase)) {
        $f = $f.Substring($RepoRoot.Length).TrimStart('/')
    }
    return $f
}

# --- Per-class analysis
$classes = foreach ($c in $cob.SelectNodes('/coverage/packages/package/classes/class')) {
    $file  = Get-RelPath $c.GetAttribute('filename')
    $lines = @($c.SelectNodes('lines/line'))

    $uncovered = @($lines | Where-Object { [int]$_.GetAttribute('hits') -eq 0 } |
                   ForEach-Object { [int]$_.GetAttribute('number') })
    $partial   = @($lines | Where-Object {
                       $_.GetAttribute('branch') -eq 'True' -and $_.GetAttribute('condition-coverage') -notmatch '^100%'
                   } | ForEach-Object {
                       [pscustomobject]@{ line = [int]$_.GetAttribute('number'); coverage = $_.GetAttribute('condition-coverage') }
                   })

    $complexity = 0.0
    [void][double]::TryParse($c.GetAttribute('complexity'), [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$complexity)
    if ([double]::IsNaN($complexity)) { $complexity = 0 }

    $isCritical = [bool]($critical | Where-Object { $file -like $_ })
    $gap   = $uncovered.Count + 2 * $partial.Count
    $score = $gap * (1 + [math]::Log(1 + $complexity)) * (1 + [math]::Log(1 + [int]$churn[$file])) * $(if ($isCritical) { 2 } else { 1 })

    [pscustomobject]@{
        name            = $c.GetAttribute('name')
        file            = $file
        lineRate        = [double]::Parse($c.GetAttribute('line-rate'), [Globalization.CultureInfo]::InvariantCulture)
        branchRate      = [double]::Parse($c.GetAttribute('branch-rate'), [Globalization.CultureInfo]::InvariantCulture)
        complexity      = $complexity
        churn           = [int]$churn[$file]
        critical        = $isCritical
        score           = [math]::Round($score, 2)
        uncoveredLines  = $uncovered
        partialBranches = $partial
    }
}

$inv = [Globalization.CultureInfo]::InvariantCulture
$result = [pscustomobject]@{
    generatedAt = (Get-Date).ToString('o')
    solution    = $sln
    testsPassed = ($testExit -eq 0)
    lineRate    = [double]::Parse($cob.coverage.GetAttribute('line-rate'), $inv)
    branchRate  = [double]::Parse($cob.coverage.GetAttribute('branch-rate'), $inv)
    classes     = @($classes | Select-Object name, file, lineRate, branchRate)
}
$targets = @($classes | Where-Object { $_.uncoveredLines.Count -or $_.partialBranches.Count } |
             Sort-Object score -Descending | Select-Object -First $Top)

$result  | ConvertTo-Json -Depth 6 | Set-Content (Join-Path $OutDir 'gaps.json')
ConvertTo-Json -InputObject $targets -Depth 6 | Set-Content (Join-Path $OutDir 'targets.json')
if ($SaveBaseline) { Copy-Item (Join-Path $OutDir 'gaps.json') (Join-Path $OutDir 'baseline.json') -Force }

Write-Host ("Line {0:P1} | Branch {1:P1} | Tests passed: {2} | Targets: {3}" -f `
    $result.lineRate, $result.branchRate, $result.testsPassed, $targets.Count)
Write-Host "Report: $merged/index.html"
if ($testExit) { Write-Host 'EXISTING TESTS FAIL. Fix them before generating new tests.'; exit 1 }
exit 0