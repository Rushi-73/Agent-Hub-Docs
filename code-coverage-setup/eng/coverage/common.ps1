# Shared setup: dot-sourced by every script in this folder.
$ErrorActionPreference = 'Stop'

$RepoRoot = (git -C $PSScriptRoot rev-parse --show-toplevel).Trim().Replace('\', '/')
Set-Location $RepoRoot

$TestRoot = 'server/test'
$OutDir   = 'artifacts/coverage'

function Resolve-Solution {
    param([string]$Target)
    if ($Target) { return $Target }
    $candidates = @(Get-ChildItem -Path server -File | Where-Object { $_.Extension -in '.slnx', '.sln' })
    $slnx = @($candidates | Where-Object Extension -eq '.slnx')
    if ($slnx.Count -eq 1)       { return "server/$($slnx[0].Name)" }
    if ($candidates.Count -eq 1) { return "server/$($candidates[0].Name)" }
    throw "Found $($candidates.Count) solution files in server/. Pass -Target server/<name>.slnx"
}