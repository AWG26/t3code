<#
.SYNOPSIS
    Checks tracked npm dependencies for drift between the lockfile and npm's published latest.

.DESCRIPTION
    Layer 2 of the GREEDO environmental-freshness stack (sibling to sync-fork.ps1,
    which handles git/upstream drift). This handles a different class of event:
    a provider SDK (or any tracked package) publishes a new version with new
    model/capability knowledge, but T3's own bundled copy is frozen at whatever
    the lockfile resolved at last install -- invisible to T3's own in-app
    "provider update" dialog, which updates external CLI binaries, not this.

    Real incident this exists to catch (2026-12-03): @anthropic-ai/claude-agent-sdk
    pinned at 0.3.321 in pnpm-lock.yaml while npm had 0.3.336 published -- new
    Claude models (Sonnet 5, Haiku 5.5, etc.) did not appear in T3's model
    dropdown even after the user updated providers and restarted, because the
    new model knowledge ships inside the SDK package itself.

    Tracked packages are config, not a hardcoded assumption about any one
    release -- edit $TrackedPackages below to add/remove packages.

.PARAMETER RepoDir
    Root of the local t3code clone/worktree to check. Default: C:\t3worktree\greedo

.PARAMETER StatusFile
    Path to write freshness status JSON. Default: <RepoDir>\.greedo\dependency-freshness-status.json
#>
param(
    [string]$RepoDir    = "C:\t3worktree\greedo",
    [string]$StatusFile = ""
)

$ErrorActionPreference = "Stop"
if (-not $StatusFile) { $StatusFile = Join-Path $RepoDir ".greedo\dependency-freshness-status.json" }

# Packages whose version drift directly affects which AI models/capabilities T3 can surface.
# Add a package here when its own release notes (not just T3's code) gate a user-visible feature.
$TrackedPackages = @(
    "@anthropic-ai/claude-agent-sdk",
    "@anthropic-ai/sdk",
    "@modelcontextprotocol/sdk"
)

$logLine = { param($msg) Write-Host "$(Get-Date -Format 'HH:mm:ss') $msg" }

function Get-LockedVersion {
    param([string]$PackageName, [string]$LockfilePath)
    # pnpm-lock.yaml keys look like: '@scope/name@1.2.3':  or  '@scope/name@1.2.3(peer...)':
    $escaped = [regex]::Escape($PackageName)
    $pattern = "^\s*'?$escaped@([0-9][^'""(\s:]*)"
    $match = Select-String -Path $LockfilePath -Pattern $pattern | Select-Object -First 1
    if (-not $match) { return $null }
    return $match.Matches[0].Groups[1].Value
}

function Get-NpmLatestVersion {
    param([string]$PackageName)
    $result = & npm view $PackageName version 2>&1
    if ($LASTEXITCODE -ne 0) { return $null }
    return ($result | Select-Object -Last 1).ToString().Trim()
}

$lockfilePath = Join-Path $RepoDir "pnpm-lock.yaml"
if (-not (Test-Path $lockfilePath)) {
    & $logLine "ERROR: no pnpm-lock.yaml at $lockfilePath"
    exit 1
}

$results = @()
$driftFound = $false

foreach ($package in $TrackedPackages) {
    & $logLine "Checking $package..."
    $locked = Get-LockedVersion -PackageName $package -LockfilePath $lockfilePath
    $latest = Get-NpmLatestVersion -PackageName $package

    $entry = [ordered]@{
        package = $package
        locked  = $locked
        latest  = $latest
        drifted = $false
    }

    if ($locked -and $latest -and ($locked -ne $latest)) {
        $entry.drifted = $true
        $driftFound = $true
        & $logLine "  DRIFT: locked=$locked latest=$latest"
    } elseif ($locked -and $latest) {
        & $logLine "  current: $locked"
    } else {
        & $logLine "  could not resolve (locked=$locked latest=$latest)"
    }

    $results += [pscustomobject]$entry
}

$status = [ordered]@{
    timestamp    = (Get-Date -Format "o")
    repoDir      = $RepoDir
    driftFound   = $driftFound
    packages     = $results
}

$status | ConvertTo-Json -Depth 5 | Set-Content -Path $StatusFile -Encoding UTF8
& $logLine "Status written to $StatusFile"

if ($driftFound) {
    & $logLine "Dependency drift detected -- see status file for details. Bumping requires a lockfile update + rebuild, not just an in-app provider update."
    exit 2
}
exit 0
