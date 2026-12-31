# tools/Test-ReleaseGate.ps1
# Verifies that tools/tag-release.ps1's preconditions actually FAIL when broken.
#
# Why this exists: #37's fourth acceptance criterion, which restates the rule recorded on
# #20 -- "a check only ever seen to pass is not a check". Every precondition in the release
# gate had only ever been observed passing, so none of them was known to work. This drives
# the real script against a throwaway sandbox with exactly one precondition broken per case
# and asserts the SPECIFIC failure, then a CONTROL case asserting that an unbroken sandbox
# gets all the way through.
#
# The specific-message assertion is what makes each case meaningful: without it a case
# "passes" whenever the gate fails for any reason at all, including an earlier precondition
# firing first, which is the most likely way for this harness to fool itself.
#
# THE SANDBOX IS BUILT FROM THE WORKING TREE, NOT FROM HEAD. A git clone would test the
# gate as committed, which is the wrong thing when you are about to commit a change to it.
# So the tree is copied, committed into a fresh repo, and pushed to a local bare origin --
# which also gives the origin-related preconditions something real to talk to. A fresh
# `git init` has no hooks, so the pre-commit version bump does not fire and Info.pas keeps
# the value the working tree has.
#
# Usage:
#   pwsh tools/Test-ReleaseGate.ps1                 # all cases
#   pwsh tools/Test-ReleaseGate.ps1 -SkipSlow       # only cases that fail before the pipeline
#   pwsh tools/Test-ReleaseGate.ps1 -KeepSandbox    # leave the sandbox for inspection

[CmdletBinding()]
param(
  [Parameter(HelpMessage='Skip cases that have to run the full release pipeline')]
  [switch] $SkipSlow,

  [Parameter(HelpMessage='Do not delete the sandbox afterwards')]
  [switch] $KeepSandbox,

  [Parameter(HelpMessage='Run only cases whose name matches this wildcard')]
  [string] $Name = '*'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$sandbox  = Join-Path ([IO.Path]::GetTempPath()) ("radnt-gate-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
$work     = Join-Path $sandbox 'work'
$originBare = Join-Path $sandbox 'origin.git'

function Write-Head([string]$Text) { Write-Host ""; Write-Host $Text -ForegroundColor White }
function Write-Info([string]$Text) { Write-Host "  $Text" -ForegroundColor DarkGray }

# The interpreter by ABSOLUTE path, resolved once. The git-not-on-PATH case replaces PATH
# for the gate process, and `& pwsh` resolves the NAME at launch time -- from the already
# replaced PATH -- so it failed with "the term 'pwsh' is not recognized" before the gate
# ever started. $PSHOME is where the running pwsh lives, so this cannot drift from it.
$pwshExe = Join-Path $PSHOME 'pwsh.exe'
if (-not (Test-Path -LiteralPath $pwshExe)) { throw "cannot locate pwsh.exe under PSHOME ($PSHOME)" }

# git in the sandbox, failing loudly: a silent setup failure would make every case fail for
# the wrong reason, which is exactly what this harness exists to rule out.
#
# DELIBERATELY A SIMPLE FUNCTION -- no CmdletBinding, no param block, everything through
# $args. As an ADVANCED function it had a parameter-binding bug that took a while to find:
# `Sandbox-Git tag -d $t` bound `-d` to the common parameter -Debug by prefix match instead
# of passing it to git, so the reset ran `git tag <name>` and CREATED the tag it was trying
# to delete. Every case after the tag case then died with "tag already exists". A simple
# function has no parameters for a git flag to collide with.
function Sandbox-Git {
  $out = & git -C $work @args 2>&1
  if ($LASTEXITCODE -ne 0) { throw "sandbox git $($args -join ' ') failed (exit $LASTEXITCODE):`n$out" }
  return $out
}

# ---------------------------------------------------------------------------
# Build the sandbox
# ---------------------------------------------------------------------------

Write-Head "Building sandbox at $sandbox"

New-Item -ItemType Directory -Path $work -Force | Out-Null

# THE FILE LIST COMES FROM GIT, NOT FROM THE FILESYSTEM, and that is not a refinement --
# a plain copy produces a sandbox that cannot be committed. The repo's .gitignore
# blanket-ignores *.md, *.json, *.bat and /tools/*.ps1; every tracked file matching those
# is tracked because it PREDATES the rule, not because the rule permits it. So a fresh
# `git init` plus `git add -A` over a copied tree silently drops CHANGELOG.md, README.md,
# tag-release.ps1 and most of source/ and test/ -- measured, 33 of 51 files -- and the
# first case then fails with "nothing to commit" rather than for its own reason.
#
# So: take exactly what a commit from the real repo would contain -- everything git tracks,
# plus anything untracked-but-visible (a new file this change adds), minus anything staged
# for deletion -- and force it in past the ignore rules on the other side.
$trackedFiles   = @(& git -C $repoRoot ls-files)
$porcelain      = @(& git -C $repoRoot status --porcelain -uall)
$untrackedFiles = @($porcelain | Where-Object { $_ -like '?? *' } | ForEach-Object { $_.Substring(3).Trim('"') })
$deletedFiles   = @($porcelain | Where-Object { $_ -match '^.D ' } | ForEach-Object { $_.Substring(3).Trim('"') })
$seedFiles      = @(($trackedFiles + $untrackedFiles) | Sort-Object -Unique | Where-Object { $deletedFiles -notcontains $_ })

if ($seedFiles.Count -lt 20) { throw "only $($seedFiles.Count) files to seed the sandbox -- git ls-files looks wrong" }

foreach ($rel in $seedFiles) {
  $src = Join-Path $repoRoot $rel
  if (-not (Test-Path -LiteralPath $src)) { continue }   # a staged-but-absent path
  $dst = Join-Path $work $rel
  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dst) | Out-Null
  Copy-Item -LiteralPath $src -Destination $dst -Force
}

Write-Info "seeded $($seedFiles.Count) files from the working tree ($($untrackedFiles.Count) of them untracked)"

& git -c init.defaultBranch=master init --quiet $work
Sandbox-Git config user.name  'Release Gate Harness' | Out-Null
Sandbox-Git config user.email 'harness@localhost'    | Out-Null
Sandbox-Git config commit.gpgsign false             | Out-Null
# --force, for the ignore-rule reason above. Safe because the list came from git rather
# than from a directory walk, so there is no build output in it to sweep up.
Sandbox-Git add --force -- @seedFiles                | Out-Null
Sandbox-Git commit -q -m 'sandbox baseline'          | Out-Null

$sandboxTracked = @(Sandbox-Git ls-files).Count
if ($sandboxTracked -ne $seedFiles.Count) {
  throw "sandbox tracks $sandboxTracked files but $($seedFiles.Count) were seeded -- the ignore rules swallowed some"
}
Write-Info "sandbox tracks all $sandboxTracked seeded files"

& git init --quiet --bare $originBare
Sandbox-Git remote add origin $originBare | Out-Null
Sandbox-Git push -q -u origin master      | Out-Null
Sandbox-Git remote set-head origin -a     | Out-Null

$baseline = (Sandbox-Git rev-parse HEAD).Trim()
Write-Info "baseline commit $($baseline.Substring(0,8)), origin at $originBare"

# The version the sandbox can legitimately tag: whatever the copied Info.pas says. Read it
# the same way the gate does, so the harness cannot disagree with it about the value.
$infoText = Get-Content -LiteralPath (Join-Path $work 'source' 'radNullable.Info.pas') -Raw
if ($infoText -notmatch "(?m)^\s*Version\s*=\s*'([^']+)';") { throw 'no Version constant in the copied Info.pas' }
$goodVersion = $Matches[1]
Write-Info "sandbox version $goodVersion"

# ---------------------------------------------------------------------------
# Case runner
# ---------------------------------------------------------------------------

$results = [System.Collections.Generic.List[pscustomobject]]::new()

# Returns the sandbox to the baseline in every respect a precondition can see. The ORDER
# matters and each step earned its place: without the checkout, the branch case leaves the
# sandbox on a side branch and the next two cases fail at the BRANCH check instead of their
# own -- which the message assertion caught, and a bare "did it fail" assertion would not
# have. Without the fetch, re-adding origin leaves no remote-tracking ref and `set-head`
# errors out.
function Reset-Sandbox {
  Sandbox-Git checkout -q --force master    | Out-Null
  Sandbox-Git reset -q --hard $baseline     | Out-Null
  Sandbox-Git clean -qfd                    | Out-Null

  foreach ($b in @(Sandbox-Git branch --format='%(refname:short)')) {
    if ($b -and $b -ne 'master') { Sandbox-Git branch -qD $b | Out-Null }
  }
  foreach ($t in @(Sandbox-Git tag)) { if ($t) { Sandbox-Git tag -d $t | Out-Null } }

  if (-not (@(Sandbox-Git remote) -contains 'origin')) {
    Sandbox-Git remote add origin $originBare | Out-Null
  }
  Sandbox-Git fetch -q origin               | Out-Null
  Sandbox-Git remote set-head origin -a     | Out-Null
  Sandbox-Git push -q --force origin master | Out-Null

  # The harness asserting its OWN precondition. A case that leaves the tree dirty makes the
  # next cases fail at the working-tree check instead of their own, and the control fail
  # last of all -- three cases away from the cause. Better to stop here and name it.
  $dirt = @(Sandbox-Git status --porcelain) | Where-Object { $_ }
  if ($dirt) { throw "reset left the sandbox dirty, so the next case cannot be trusted:`n$($dirt -join "`n")" }
}

function Invoke-Case {
  param(
    [Parameter(Mandatory)][string]   $CaseName,
    [string]                         $Expect = '', # fragment the failure must contain
    [string]                         $Version = $goodVersion,
    [string[]]                       $ExtraArgs = @(),
    [scriptblock]                    $Break = {},  # the perturbation; empty for the control
    [hashtable]                      $Env = @{},   # env overrides for the gate process only
    [string]                         $GatePath = '', # a gate outside the sandbox repo (P4)
    [switch]                         $ExpectPass,  # the CONTROL: must get through instead
    [switch]                         $Slow
  )

  # A failure case with no fragment would pass on ANY failure, including an earlier
  # precondition firing -- a vacuous case, and the exact way this harness could fool itself.
  if (-not $ExpectPass -and [string]::IsNullOrWhiteSpace($Expect)) {
    throw "case '$CaseName' asserts no message; give it -Expect or mark it -ExpectPass"
  }

  if ($CaseName -notlike $Name) { return }
  if ($Slow -and $SkipSlow) {
    $results.Add([pscustomobject]@{ Case = $CaseName; Result = 'skipped'; Detail = '-SkipSlow' })
    Write-Host "  skip  $CaseName" -ForegroundColor DarkGray
    return
  }

  Reset-Sandbox
  & $Break

  $gate = if ($GatePath) { $GatePath } else { Join-Path $work 'tools' 'tag-release.ps1' }
  $argList = @('-NoProfile', '-File', $gate, '-Version', $Version, '-WhatIf') + $ExtraArgs

  # Environment overrides apply to the gate PROCESS only, and are restored even if it
  # throws -- a leaked PATH or GH_CONFIG_DIR would silently break every later case.
  $savedEnv = @{}
  foreach ($k in $Env.Keys) { $savedEnv[$k] = [Environment]::GetEnvironmentVariable($k) }
  try {
    foreach ($k in $Env.Keys) { Set-Item -Path "env:$k" -Value $Env[$k] }
    $output = & $pwshExe @argList 2>&1 | Out-String
    $code   = $LASTEXITCODE
  } finally {
    foreach ($k in $Env.Keys) {
      if ($null -eq $savedEnv[$k]) { Remove-Item -Path "env:$k" -ErrorAction SilentlyContinue }
      else { Set-Item -Path "env:$k" -Value $savedEnv[$k] }
    }
  }

  if ($ExpectPass) {
    $ok     = ($code -eq 0) -and ($output -match 'All checks passed')
    $detail = if ($ok) { 'reached the WhatIf summary' } else { "exit $code; did not reach 'All checks passed'" }
  }
  else {
    # BOTH halves matter. A non-zero exit alone only says something failed, and the most
    # likely wrong answer is an EARLIER precondition firing -- which the fragment catches.
    $failed   = $code -ne 0
    $matched  = $output -match [regex]::Escape($Expect)
    $ok       = $failed -and $matched
    $detail   = if (-not $failed)      { "exited 0 -- the gate did NOT fail" }
                elseif (-not $matched) { "failed, but not for this reason (wanted: $Expect)" }
                else                   { 'failed with the expected message' }
  }

  $results.Add([pscustomobject]@{ Case = $CaseName; Result = $(if ($ok) { 'ok' } else { 'FAILED' }); Detail = $detail })
  if ($ok) { Write-Host "  ok    $CaseName" -ForegroundColor Green }
  else {
    Write-Host "  FAIL  $CaseName -- $detail" -ForegroundColor Red
    $output -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -Last 10 |
      ForEach-Object { Write-Host "          $_" -ForegroundColor DarkGray }
  }
}

# ---------------------------------------------------------------------------
# Cases -- one broken precondition each, cheapest first
# ---------------------------------------------------------------------------

Write-Head "Running cases"

# P1. Nothing to break in the tree: a version that does not match Info.pas is the break.
Invoke-Case -CaseName 'P1 version mismatch' -Version '9.9.9.9' `
  -Expect "but -Version is '9.9.9.9'"

# P2. Reach P1 with the right version, then remove the section P2 wants.
Invoke-Case -CaseName 'P2 CHANGELOG section missing' `
  -Expect 'section found in CHANGELOG.md' `
  -Break {
    $cl = Join-Path $work 'CHANGELOG.md'
    (Get-Content -LiteralPath $cl -Raw) -replace "## v$([regex]::Escape($goodVersion))", '## vREMOVED' |
      Set-Content -LiteralPath $cl -NoNewline
    Sandbox-Git commit -q -a -m 'break: changelog section' | Out-Null
    Sandbox-Git push -q --force origin master | Out-Null
  }

# P3a. gh present but not authenticated. GH_CONFIG_DIR is pointed at an empty directory so
# gh has no stored credentials, and the two token variables are cleared so it cannot fall
# back to one -- without that this case passes on a machine with GH_TOKEN exported and
# fails on one without, which is the worst kind of test.
Invoke-Case -CaseName 'P3a gh not authenticated' `
  -Expect 'gh is not authenticated' `
  -Env @{ GH_CONFIG_DIR = (New-Item -ItemType Directory -Force -Path (Join-Path $sandbox 'empty-gh-config')).FullName
          GH_TOKEN = ''; GITHUB_TOKEN = '' }

# P3b. git missing from PATH entirely. System32 only, which is enough for the gate to start
# and nowhere near enough for it to find git.
Invoke-Case -CaseName 'P3b git not on PATH' `
  -Expect 'git is not available on PATH' `
  -Env @{ PATH = (Join-Path $env:SystemRoot 'System32') }

# P4. The gate run from a tree that is not a git repository at all. It needs its own copy
# outside the sandbox repo, with just enough beside it to get past preconditions 1 and 2 --
# otherwise this would report a version or CHANGELOG failure instead of the one it is for.
Invoke-Case -CaseName 'P4 not a git repository' `
  -Expect 'Not inside a git repository' `
  -GatePath (Join-Path $sandbox 'norepo' 'tools' 'tag-release.ps1') `
  -Break {
    $norepo = Join-Path $sandbox 'norepo'
    Remove-Item -Recurse -Force -LiteralPath $norepo -ErrorAction SilentlyContinue
    foreach ($rel in @('tools\tag-release.ps1', 'source\radNullable.Info.pas', 'CHANGELOG.md')) {
      $dst = Join-Path $norepo $rel
      New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dst) | Out-Null
      Copy-Item -LiteralPath (Join-Path $work $rel) -Destination $dst -Force
    }
  }

# P5. A side branch, with origin/HEAD still pointing at master.
Invoke-Case -CaseName 'P5 wrong branch' `
  -Expect "Must be on 'master' to tag a release" `
  -Break { Sandbox-Git checkout -q -b sidebranch | Out-Null }

# P6. A dirty tree. Deliberately a TRACKED file, since that is the case the gate cares
# about -- an untracked build artifact is covered by the ignore rules.
Invoke-Case -CaseName 'P6 dirty working tree' `
  -Expect 'Working tree is not clean' `
  -Break { Add-Content -LiteralPath (Join-Path $work 'README.md') -Value "`n<!-- harness dirt -->" }

# P7. No origin at all.
Invoke-Case -CaseName 'P7 origin missing' `
  -Expect "Remote 'origin' not found." `
  -Break { Sandbox-Git remote remove origin | Out-Null }

# P8. A local commit that was never pushed, so HEAD and origin diverge.
Invoke-Case -CaseName 'P8 HEAD ahead of origin' `
  -Expect 'commit(s) ahead of origin/master' `
  -Break {
    Add-Content -LiteralPath (Join-Path $work 'README.md') -Value "`n<!-- unpushed -->"
    Sandbox-Git commit -q -a -m 'break: unpushed commit' | Out-Null
  }

# P9. The tag already exists locally.
Invoke-Case -CaseName 'P9 tag already exists' `
  -Expect "already exists (local or origin)" `
  -Break { Sandbox-Git tag "v$goodVersion" | Out-Null }

# P12. A toolchain root that is not there. Runs AFTER the pipeline, so it is slow.
Invoke-Case -CaseName 'P12 toolchain root missing' -Slow `
  -ExtraArgs @('-ToolchainRoot', (Join-Path $sandbox 'no-such-toolchain-root')) `
  -Expect 'Toolchain root not found'

# P10. The pipeline itself must fail the gate. Perturbing formatting is the cheapest
# genuine failure, and it exercises the release config's format CHECK specifically.
Invoke-Case -CaseName 'P10 pipeline fails (format check)' -Slow `
  -Expect 'The pipeline failed' `
  -Break {
    $info = Join-Path $work 'source' 'radNullable.Info.pas'
    (Get-Content -LiteralPath $info -Raw) -replace "  Version = '", "      Version    =    '" |
      Set-Content -LiteralPath $info -NoNewline
    Sandbox-Git commit -q -a -m 'break: formatting' | Out-Null
    Sandbox-Git push -q --force origin master | Out-Null
  }

# P10b. A FAILING TEST must fail the gate (#35: "a failing combination fails the release
# gate"). Flipping the smoke test's assertion is the cheapest genuine failure that reaches
# the Test step -- the whole suite has to build first, so this is the slowest case here.
# It fails in every combination rather than only one, which is weaker than per-combination
# detection but is the realistic shape: the gate's job is to refuse when ANY run fails.
Invoke-Case -CaseName 'P10b a failing test fails the gate' -Slow `
  -Expect 'The pipeline failed' `
  -Break {
    $smoke = Join-Path $work 'test' 'Test.radNullable.Smoke.pas'
    (Get-Content -LiteralPath $smoke -Raw) -replace
      "Assert\.IsTrue\(True, 'Smoketest - should be true'\);", "Assert.IsTrue(False, 'Smoketest - should be true');" |
      Set-Content -LiteralPath $smoke -NoNewline
    Sandbox-Git commit -q -a -m 'break: failing smoke test' | Out-Null
    Sandbox-Git push -q --force origin master | Out-Null
  }

# P10c. An UNAVAILABLE COMBINATION must be reported, never silently dropped (#35). Points
# one portable job's toolchain at a path that is not there; the gate must fail rather than
# quietly run nine of ten. Distinct from P12, which covers the demo compile's own root.
Invoke-Case -CaseName 'P10c unavailable toolchain is not skipped' -Slow `
  -Expect 'The pipeline failed' `
  -Break {
    $cfg = Join-Path $work 'delphici-release.json'
    (Get-Content -LiteralPath $cfg -Raw) -replace
      'rad-buildfiles-d27\.10\.4-Sydney', 'rad-buildfiles-d27.10.4-DOES-NOT-EXIST' |
      Set-Content -LiteralPath $cfg -NoNewline
    Sandbox-Git commit -q -a -m 'break: missing portable toolchain' | Out-Null
    Sandbox-Git push -q --force origin master | Out-Null
  }

# P11. A committed badge that a fresh run disagrees with.
Invoke-Case -CaseName 'P11 stale committed badge' -Slow `
  -Expect 'differ from what is committed at HEAD' `
  -Break {
    $badge = Join-Path $work 'assets' 'test' 'test-badge.svg'
    (Get-Content -LiteralPath $badge -Raw) -replace '129 passed', '128 passed' |
      Set-Content -LiteralPath $badge -NoNewline
    Sandbox-Git commit -q -a -m 'break: stale badge' | Out-Null
    Sandbox-Git push -q --force origin master | Out-Null
  }

# P13. The pinned compiler resolution must be asserted, not assumed (#35). Rewriting one
# expected path in the gate's own toolchain map is the honest break: it proves the check
# compares against that map rather than against whatever the resolver happened to return,
# which a check written the lazy way would do and would never fail.
Invoke-Case -CaseName 'P13 unexpected compiler resolution' -Slow `
  -Expect 'resolved an unexpected compiler' `
  -Break {
    $gate = Join-Path $work 'tools' 'tag-release.ps1'
    (Get-Content -LiteralPath $gate -Raw) -replace
      "Win64 = 'bin\\dcc64\.exe'", "Win64 = 'bin64\dcc64.exe'" |
      Set-Content -LiteralPath $gate -NoNewline
    Sandbox-Git commit -q -a -m 'break: wrong expected compiler' | Out-Null
    Sandbox-Git push -q --force origin master | Out-Null
  }

# CONTROL. Without this the harness cannot tell "each case failed for its own reason" from
# "the gate fails no matter what" -- every case above would still report ok.
Invoke-Case -CaseName 'CONTROL unbroken sandbox passes' -Slow -ExpectPass

# ---------------------------------------------------------------------------
# Report
# ---------------------------------------------------------------------------

Write-Head "Results"
$results | Format-Table -AutoSize | Out-String | Write-Host

$failedCount  = @($results | Where-Object { $_.Result -eq 'FAILED' }).Count
$skippedCount = @($results | Where-Object { $_.Result -eq 'skipped' }).Count
$okCount      = @($results | Where-Object { $_.Result -eq 'ok' }).Count

if (-not $KeepSandbox) {
  Remove-Item -Recurse -Force -LiteralPath $sandbox -ErrorAction SilentlyContinue
  Write-Info "sandbox removed"
} else {
  Write-Info "sandbox kept at $sandbox"
}

Write-Host ""
if ($failedCount -gt 0) {
  Write-Host "$failedCount case(s) FAILED, $okCount ok, $skippedCount skipped" -ForegroundColor Red
  exit 1
}
Write-Host "$okCount case(s) ok, $skippedCount skipped" -ForegroundColor Green
exit 0
