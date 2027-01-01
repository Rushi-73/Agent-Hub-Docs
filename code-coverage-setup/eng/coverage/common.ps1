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
    $projects = @(
        Get-ChildItem -Path $ServerRoot -Recurse -Filter *.csproj -File |
        Where-Object { $_.FullName -notmatch '[\\/](bin|obj|node_modules)[\\/]' } |
        ForEach-Object { [IO.Path]::GetRelativePath($RepoRoot, $_.FullName).Replace('\', '/') } |
        Where-Object { $p = $_; -not ($ExcludeProjects | Where-Object { $p -like $_ }) } |
        Sort-Object
    )
    if (-not $projects) { throw "No .csproj files found under $ServerRoot/" }

    $slnDir   = "$OutDir/sln"
    $sln      = "$slnDir/server.slnx"
    $listFile = "$slnDir/projects.txt"
    $current  = $projects -join "`n"

    # Reuse if the project list hasn't changed
    if ((Test-Path $sln) -and (Test-Path $listFile) -and ((Get-Content $listFile -Raw).Trim() -eq $current)) {
        return $sln
    }

    Remove-Item $slnDir -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force $slnDir | Out-Null

    dotnet new sln --name server --output $slnDir --format slnx | Out-Null
    if ($LASTEXITCODE) { throw 'dotnet new sln failed' }

    dotnet sln $sln add --in-root @projects | Out-Null
    if ($LASTEXITCODE) { throw 'dotnet sln add failed' }

    Set-Content $listFile $current
    Write-Host "Generated $sln with $($projects.Count) projects"
    return $sln
}