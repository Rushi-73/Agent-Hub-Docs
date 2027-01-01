# Shared setup: dot-sourced by every script in this folder.
$ErrorActionPreference = 'Stop'

$RepoRoot = (git -C $PSScriptRoot rev-parse --show-toplevel).Trim().Replace('\', '/')
Set-Location $RepoRoot

$ServerRoot = 'server'
$TestRoot   = 'server/test'
$OutDir     = 'artifacts/coverage'

# Projects to leave out of the generated solution (wildcards, relative to repo root).
# Example: 'server/samples/*', 'server/tools/Legacy/*'
$ExcludeProjects = @()

function Test-WindowsOnlyProject([string]$Project) {
    # Evaluate the project (no restore/build), which includes Directory.Build.props
    $json = dotnet msbuild $Project -getProperty:TargetFramework -getProperty:TargetFrameworks 2>$null
    if ($LASTEXITCODE -eq 0 -and $json) {
        $props = (($json | Out-String) | ConvertFrom-Json).Properties
        $tfms  = @("$($props.TargetFramework);$($props.TargetFrameworks)" -split ';' |
                   ForEach-Object { $_.Trim() } | Where-Object { $_ })
    }
    else {
        # Fallback: read TFMs straight from the .csproj text
        $text = Get-Content $Project -Raw
        $tfms = @([regex]::Matches($text, '<TargetFrameworks?>([^<]+)<') |
                  ForEach-Object { $_.Groups[1].Value -split ';' } |
                  ForEach-Object { $_.Trim() } | Where-Object { $_ })
    }
    if (-not $tfms) { return $false }

    $windows = @($tfms | Where-Object { $_ -match '-windows' })
    if ($windows.Count -gt 0 -and $windows.Count -lt $tfms.Count) {
        Write-Warning "$Project multi-targets Windows and non-Windows ($($tfms -join ';')). Kept; add it to `$ExcludeProjects if it fails to build."
    }
    return ($windows.Count -gt 0 -and $windows.Count -eq $tfms.Count)
}

function Resolve-Solution {
    param([string]$Target)
    if ($Target) { return $Target }

    # 1. Use a real solution in server/ if there is exactly one
    $slns = @(Get-ChildItem -Path $ServerRoot -File | Where-Object { $_.Extension -in '.slnx', '.sln' })
    $slnx = @($slns | Where-Object Extension -eq '.slnx')
    if ($slnx.Count -eq 1) { return "$ServerRoot/$($slnx[0].Name)" }
    if ($slns.Count -eq 1) { return "$ServerRoot/$($slns[0].Name)" }
    if ($slns.Count -gt 1) { throw "Found $($slns.Count) solution files in $ServerRoot/. Pass -Target <path>." }

    # 2. No solution: generate one from all .csproj files under server/
    $all = @(
        Get-ChildItem -Path $ServerRoot -Recurse -Filter *.csproj -File |
        Where-Object { $_.FullName -notmatch '[\\/](bin|obj|node_modules)[\\/]' } |
        ForEach-Object { [IO.Path]::GetRelativePath($RepoRoot, $_.FullName).Replace('\', '/') } |
        Where-Object { $p = $_; -not ($ExcludeProjects | Where-Object { $p -like $_ }) } |
        Sort-Object
    )
    if (-not $all) { throw "No .csproj files found under $ServerRoot/" }

    $slnDir   = "$OutDir/sln"
    $sln      = "$slnDir/server.slnx"
    $listFile = "$slnDir/projects.raw.txt"
    $cacheKey = "os=$(if ($IsWindows) { 'windows' } else { 'other' })`n" + ($all -join "`n")

    # Reuse if the project list and OS haven't changed
    if ((Test-Path $sln) -and (Test-Path $listFile) -and ((Get-Content $listFile -Raw).Trim() -eq $cacheKey.Trim())) {
        return $sln
    }

    # On Linux/macOS, drop projects that only target Windows
    $windowsOnly = @()
    if (-not $IsWindows) {
        Write-Host "Checking $($all.Count) projects for Windows-only targets..."
        $windowsOnly = @($all | Where-Object { Test-WindowsOnlyProject $_ })
    }
    $projects = @($all | Where-Object { $_ -notin $windowsOnly })
    if (-not $projects) { throw 'All projects are Windows-only; run this on Windows.' }

    Remove-Item $slnDir -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force $slnDir | Out-Null

    dotnet new sln --name server --output $slnDir --format slnx | Out-Null
    if ($LASTEXITCODE) { throw 'dotnet new sln failed' }

    dotnet sln $sln add --in-root @projects | Out-Null
    if ($LASTEXITCODE) { throw 'dotnet sln add failed' }

    Set-Content $listFile $cacheKey
    if ($windowsOnly) {
        $windowsOnly | Set-Content "$slnDir/excluded-windows.txt"
        Write-Host "Skipped $($windowsOnly.Count) Windows-only project(s) (cannot build on this OS):"
        $windowsOnly | ForEach-Object { Write-Host "  - $_" }
        $skippedTests = @($windowsOnly | Where-Object { $_ -like "$TestRoot/*" })
        if ($skippedTests) {
            Write-Warning "$($skippedTests.Count) TEST project(s) skipped. Their coverage must be measured on Windows."
        }
    }
    Write-Host "Generated $sln with $($projects.Count) projects"
    return $sln
}