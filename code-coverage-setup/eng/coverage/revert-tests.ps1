<#
.SYNOPSIS
  Safely undo generated test files. Refuses any path outside server/test.
.EXAMPLE
  pwsh -NoProfile -File eng/coverage/revert-tests.ps1 -Files "server/test/A.Tests/FooTests.cs,server/test/A.Tests/BarTests.cs"
#>
param([Parameter(Mandatory)][string]$Files)
. "$PSScriptRoot/common.ps1"
$testPattern = '^' + [regex]::Escape($TestRoot) + '/'

$list = $Files -split '[,;]' | ForEach-Object { $_.Trim().Replace('\', '/') } | Where-Object { $_ }
foreach ($f in $list) {
    if ([IO.Path]::IsPathRooted($f)) { $f = [IO.Path]::GetRelativePath($RepoRoot, $f).Replace('\', '/') }
    if ($f -notmatch $testPattern) { Write-Warning "Refusing to touch non-test path: $f"; continue }

    git ls-files --error-unmatch -- $f 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0) { git checkout HEAD -- $f; Write-Host "Restored $f" }
    elseif (Test-Path $f)    { Remove-Item $f -Force; Write-Host "Deleted new file $f" }
    else                     { Write-Host "Not found: $f" }
}
exit 0