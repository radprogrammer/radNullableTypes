# tools/tag-release.ps1
# Creates and pushes a vW.X.Y.Z release tag for radNullableTypes, then creates the
# GitHub release with the matching CHANGELOG section as its body and a focused source
# archive attached (the three units under source/, plus LICENSE and README.md --
# unlike GitHub's auto-generated archives, which hold the whole repository).
#
# Requires: PowerShell 7+, git and gh on PATH, and the Delphi.PowerShell.CI module.
#
# Usage:
#   pwsh tools/tag-release.ps1 -Version 1.0.49.0 -WhatIf     # dry run -- see below
#   pwsh tools/tag-release.ps1 -Version 1.0.49.0
#
# WHAT -WhatIf ACTUALLY DOES (#37 item 3). It creates and pushes NOTHING: no tag, no
# release, no archive upload. `ShouldProcess` gates every one of those. It is NOT inert,
# though, and the header used to claim it "mutates nothing", which was wrong:
#
#   - it runs `git fetch --tags origin`, so local tag refs are updated
#   - it runs the WHOLE release pipeline, which rebuilds every exe and regenerates the
#     tracked badges and the test summary under assets/
#
# Both are deliberate, and skipping them would cost more than the honesty does. Without
# the fetch, the tag-existence precondition checks a stale view of origin and a dry run
# could pass for a tag that already exists there. Without the pipeline, a dry run stops
# demonstrating the thing it is mainly good for -- that the gate WOULD pass -- which is
# the interaction that ticket asks to resolve deliberately rather than by default.
#
# AND THE PIPELINE ONLY RUNS BECAUSE IT IS ASKED TO. WhatIfPreference propagates into every
# nested ShouldProcess-aware cmdlet, so until preconditions 10 and 12 were given an explicit
# -WhatIf:$false a dry run NARRATED the whole pipeline -- reporting [OK] for every step
# without building, testing or checking anything -- and 10, 11 and 12 all passed vacuously.
# The paragraph above described what the dry run was supposed to do, not what it did. Found
# by tools/Test-ReleaseGate.ps1; see the note at precondition 10.
#
# What makes this safe to leave running is the release config: it CHECKS formatting
# rather than rewriting it, so a dry run cannot alter source/. The artifacts it does
# rewrite are the ones precondition 11 then asserts are byte-identical, so a dry run on a
# clean tree leaves a clean tree. The exception is CodeCoverage_Summary.md, which carries
# a generation timestamp and will show as modified -- expected, and excluded from the
# check for exactly that reason.
#
# Every precondition is validated BEFORE anything is created or pushed:
#   - Version argument is four parts (W.X.Y.Z), matching this repo's WinVer scheme
#   - Version matches the Version constant in source/radNullable.Info.pas at HEAD
#   - CHANGELOG.md has a "## vW.X.Y.Z" section, and it is not empty
#   - git and gh are available, and gh is authenticated
#   - Inside a git repository, on origin's default branch, with a clean working tree
#   - origin exists, and local HEAD equals origin/<default branch>
#   - The tag does not already exist locally or on origin
#   - The full pipeline passes via delphici-RELEASE.json -- which differs from the dev
#     loop's delphici-test.json in two ways that matter here: it CHECKS formatting rather
#     than rewriting it (so a release cannot test one tree and ship another), and it builds
#     and runs the suite on all four supported Delphi versions, both platforms, plus Release
#     as well as Debug on the installed one
#   - The committed coverage badge matches that fresh run, so a stale badge cannot ship
#   - The demo compiles on every supported Delphi version from the 10.4 floor up
#   - Each of those toolchains resolves the compiler this script expects it to, so a
#     change to delphi-dccbuild's probe order cannot silently swap compilers
#
# And after the tag exists, before the release is published:
#   - The source archive built from the tag contains every expected entry
#
# Release builds only ever move forward from a green state: nothing is tagged unless
# the suite passes and the library still compiles on the floor.

[CmdletBinding(SupportsShouldProcess, ConfirmImpact='High')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '',
  Justification = 'Write-Host is required for colored interactive console output.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingPositionalParameters', '',
  Justification = 'Invoke-Git uses ValueFromRemainingArguments for variadic git args; positional use is intentional.')]
param(
  [Parameter(Mandatory=$true, HelpMessage='Four-part version to tag, e.g. 1.0.49.0')]
  [ValidatePattern('^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$')]
  [string] $Version,

  [Parameter(HelpMessage='Skip the branch check (use when hotfixing from a non-default branch)')]
  [switch] $SkipBranchCheck,

  [Parameter(HelpMessage='Skip the cross-version compile gate (faster, but stops proving the 10.4 floor)')]
  [switch] $SkipCrossVersion,

  [Parameter(HelpMessage='Root holding the portable per-version Delphi toolchains')]
  [string] $ToolchainRoot = 'G:\radprogrammer'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

function Write-Step([string]$Message) { Write-Host "  $Message" -ForegroundColor Cyan }
function Write-Ok  ([string]$Message) { Write-Host "  ok  $Message" -ForegroundColor Green }
function Write-Warn([string]$Message) { Write-Host "  warn  $Message" -ForegroundColor Yellow }

function Fail([string]$Message) {
  Write-Host ""
  Write-Host "FAIL  $Message" -ForegroundColor Red
  Write-Host ""
  throw $Message
}

function Invoke-Git {
  [CmdletBinding()]
  param([Parameter(ValueFromRemainingArguments)][string[]] $GitArgs)

  $result = & git @GitArgs 2>&1
  if ($LASTEXITCODE -ne 0) {
    Fail "git $($GitArgs -join ' ') failed (exit $LASTEXITCODE):`n$result"
  }
  return $result
}

# ---------------------------------------------------------------------------
# Resolve paths relative to the repo root (script lives in tools/)
# ---------------------------------------------------------------------------

$repoRoot      = (Resolve-Path -Path (Join-Path -Path $PSScriptRoot -ChildPath '..')).Path
$infoFile      = Join-Path $repoRoot 'source' 'radNullable.Info.pas'
$changelogFile = Join-Path $repoRoot 'CHANGELOG.md'
# The RELEASE pipeline, deliberately not the dev loop's delphici-test.json. The difference
# that forced a second file is format.check: the dev config pins "check": false, and a
# pipeline entry's own keys are merged AFTER the CLI layer, so -FormatCheck cannot override
# it -- measured. A dev-loop run would therefore reformat source/ AFTER the clean-tree
# precondition above, and the archive ships from the TAG, so the tested tree and the shipped
# tree could differ (#37). The release config also carries the full version/platform matrix.
$ciConfig      = Join-Path $repoRoot 'delphici-release.json'
$demoProject   = 'projects\NullableDemo\NullableDemo.dpr'
# The standalone script Invoke-DelphiBuild wraps for the DCCBuild engine. Used ONLY by
# precondition 13, which needs the compilerPath the module does not surface; every actual
# build still goes through the module.
$dccBuildScript = 'C:\code\delphi-dccbuild\source\delphi-dccbuild.ps1'
$tag           = "v$Version"

# The consumer-facing archive: only what the README's install step asks you to add to
# a search path, plus the licence and the usage guide. The `source/` folder is kept
# rather than flattened, because the install step names that directory and both the
# demo and the test project reference '..\..\source\radNullable.pas'.
$archiveName     = "radNullableTypes-$tag-source.zip"
$archivePaths    = @('source', 'LICENSE', 'README.md')
$archiveExpected = @(
  'source/radNullable.pas'
  'source/radNullable.Rtti.pas'
  'source/radNullable.Info.pas'
  'LICENSE'
  'README.md'
)

# The namespace list every XE2-and-later toolchain needs so flat RTL unit names
# (SysUtils, Windows, ...) resolve against the namespaced RTL.
$rtlNamespaces = @('Winapi','System.Win','Data.Win','System','Xml','Data','Vcl','Vcl.Imaging')

# Supported versions with a portable toolchain. Delphi 13 Florence has none -- it is
# the INSTALLED version, and the delphici pipeline above already builds against it,
# so the two gates together cover the whole supported range.
#
# Compilers is the EXPECTED resolution per platform, relative to the toolchain root, and it
# is pinned rather than derived -- see precondition 13. The values are measured, not
# guessed, and the 64-bit ones differ by era: 10.4 and 11 ship dcc64 in bin\ only, while 12
# moved it to bin64\ AND kept a copy in bin\. So 12 is the one where two candidates exist
# and only the resolver's probe order decides, which is exactly what #35 asked to pin.
$toolchains = @(
  @{ Label = '10.4 Sydney (the I-1 floor)'; Dir = 'rad-buildfiles-d27.10.4-Sydney'
     Compilers = @{ Win32 = 'bin\dcc32.exe'; Win64 = 'bin\dcc64.exe' } }
  @{ Label = '11 Alexandria';               Dir = 'rad-buildfiles-d28.11-Alexandria'
     Compilers = @{ Win32 = 'bin\dcc32.exe'; Win64 = 'bin\dcc64.exe' } }
  @{ Label = '12 Athens';                   Dir = 'rad-buildfiles-d29.12-Athens'
     Compilers = @{ Win32 = 'bin\dcc32.exe'; Win64 = 'bin64\dcc64.exe' } }
)

Write-Host ""
Write-Host "radNullableTypes  tag-release" -ForegroundColor White
Write-Host "=============================" -ForegroundColor White
Write-Host "  Version : $Version"
Write-Host "  Tag     : $tag"
Write-Host "  Repo    : $repoRoot"
Write-Host ""

# ---------------------------------------------------------------------------
# Precondition 1: Info.pas version matches the Version argument
# ---------------------------------------------------------------------------

Write-Step "Checking source/radNullable.Info.pas..."

if (-not (Test-Path -LiteralPath $infoFile)) { Fail "Version file not found: $infoFile" }

# Same pattern the pre-commit hook greps with, so there is one spelling of it in the repo.
$infoContent = Get-Content -LiteralPath $infoFile -Raw
if ($infoContent -notmatch "(?m)^\s*Version\s*=\s*'([^']+)';") {
  Fail "Could not find a Version constant in radNullable.Info.pas."
}

$infoVersion = $Matches[1]
if ($infoVersion -ne $Version) {
  Fail @"
Info.pas is at '$infoVersion' but -Version is '$Version'.

       Tag the version that HEAD actually shipped. Note you cannot prepare a commit
       that pins a chosen version: tools/hooks/pre-commit runs Invoke-DelphiIncVer on
       every commit, so it bumps the third part again as that commit is made. Either
       pass -Version $infoVersion, or make another commit and tag the value it lands on.
"@
}

Write-Ok "Info.pas version matches ($infoVersion)"

# ---------------------------------------------------------------------------
# Precondition 2: CHANGELOG.md has a non-empty entry for this version
# ---------------------------------------------------------------------------

Write-Step "Checking CHANGELOG.md..."

if (-not (Test-Path -LiteralPath $changelogFile)) { Fail "CHANGELOG.md not found: $changelogFile" }

$changelogLines = @(Get-Content -LiteralPath $changelogFile)
$headingPattern = "^\#\#\s+v$([regex]::Escape($Version))\s*$"
$startIndex = -1
for ($i = 0; $i -lt $changelogLines.Count; $i++) {
  if ($changelogLines[$i] -match $headingPattern) { $startIndex = $i; break }
}

if ($startIndex -lt 0) {
  Fail "No '## v$Version' section found in CHANGELOG.md. Add one before tagging."
}

# Collect the body up to the next '## ' heading -- that is the release note.
$notesLines = @()
for ($i = $startIndex + 1; $i -lt $changelogLines.Count; $i++) {
  if ($changelogLines[$i] -match '^\#\#\s') { break }
  $notesLines += $changelogLines[$i]
}
$releaseNotes = ($notesLines -join "`n").Trim()

if ([string]::IsNullOrWhiteSpace($releaseNotes)) {
  Fail "The '## v$Version' section in CHANGELOG.md is empty. A release with no notes is not useful."
}

Write-Ok "CHANGELOG.md has a non-empty entry for $Version"

# ---------------------------------------------------------------------------
# Precondition 3: git and gh are available, and gh is authenticated
# ---------------------------------------------------------------------------
# Checked up front: gh is needed only at the very end, and discovering it is missing
# AFTER the tag is pushed would leave a half-finished release.

Write-Step "Checking git..."
try {
  $gitVersion = & git --version 2>&1
  if ($LASTEXITCODE -ne 0) { throw }
} catch { Fail "git is not available on PATH." }
Write-Ok "git found ($gitVersion)"

Write-Step "Checking gh..."
try {
  $ghVersion = (& gh --version 2>&1 | Select-Object -First 1)
  if ($LASTEXITCODE -ne 0) { throw }
} catch { Fail "gh is not available on PATH. It is required to create the GitHub release." }

& gh auth status 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) { Fail "gh is not authenticated. Run 'gh auth login' first." }
Write-Ok "gh found and authenticated ($ghVersion)"

Push-Location $repoRoot
try {

  # -------------------------------------------------------------------------
  # Precondition 4: inside a git repository
  # -------------------------------------------------------------------------

  Write-Step "Checking git repository..."
  $null = & git rev-parse --git-dir 2>&1
  if ($LASTEXITCODE -ne 0) { Fail "Not inside a git repository: $repoRoot" }
  Write-Ok "inside git repository"

  # -------------------------------------------------------------------------
  # Precondition 5: current branch matches origin's default branch
  # -------------------------------------------------------------------------

  Write-Step "Checking branch..."
  $branch = (Invoke-Git rev-parse --abbrev-ref HEAD).Trim()

  $originHead = & git rev-parse --abbrev-ref origin/HEAD 2>$null
  $defaultBranch = if ($LASTEXITCODE -eq 0 -and $originHead) {
    $originHead.Trim() -replace '^origin/', ''
  } else {
    Write-Warn "origin/HEAD not set; assuming default branch is 'master'"
    'master'
  }

  if (-not $SkipBranchCheck -and $branch -ne $defaultBranch) {
    Fail "Must be on '$defaultBranch' to tag a release (currently on '$branch').`n       Switch branches, or use -SkipBranchCheck to override (not recommended)."
  }
  if ($SkipBranchCheck -and $branch -ne $defaultBranch) {
    Write-Warn "Not on '$defaultBranch' (on '$branch'); -SkipBranchCheck override active"
  } else {
    Write-Ok "on branch '$defaultBranch'"
  }

  # -------------------------------------------------------------------------
  # Precondition 6: working tree is clean
  # -------------------------------------------------------------------------

  Write-Step "Checking working tree..."
  $status = Invoke-Git status --porcelain
  if ($status) { Fail "Working tree is not clean. Commit or stash before tagging.`n`n$status" }
  Write-Ok "working tree is clean"

  # -------------------------------------------------------------------------
  # Precondition 7: origin remote exists
  # -------------------------------------------------------------------------

  Write-Step "Checking for origin remote..."
  $remotes = @((Invoke-Git remote) -split '\r?\n' | ForEach-Object { $_.Trim() })
  if ($remotes -notcontains 'origin') { Fail "Remote 'origin' not found." }
  Write-Ok "origin remote found"

  # -------------------------------------------------------------------------
  # Fetch tags so the local tag list is current before we test for the tag
  # -------------------------------------------------------------------------

  Write-Step "Fetching tags from origin..."
  Invoke-Git fetch --tags origin | Out-Null
  Write-Ok "tags fetched"

  # -------------------------------------------------------------------------
  # Precondition 8: local HEAD equals origin/<defaultBranch>
  # -------------------------------------------------------------------------

  Write-Step "Checking HEAD is up-to-date with origin/$defaultBranch..."
  $localRev  = (Invoke-Git rev-parse HEAD).Trim()
  $remoteRev = (Invoke-Git rev-parse "origin/$defaultBranch").Trim()

  if ($localRev -ne $remoteRev) {
    $behind = (Invoke-Git rev-list --count "HEAD..origin/$defaultBranch").Trim()
    $ahead  = (Invoke-Git rev-list --count "origin/$defaultBranch..HEAD").Trim()
    if ([int]$behind -gt 0 -and [int]$ahead -eq 0) {
      Fail "Local HEAD is $behind commit(s) behind origin/$defaultBranch. Run 'git pull' before tagging."
    } elseif ([int]$ahead -gt 0 -and [int]$behind -eq 0) {
      Fail "Local HEAD is $ahead commit(s) ahead of origin/$defaultBranch. Push before tagging."
    } else {
      Fail "Local HEAD has diverged from origin/$defaultBranch ($ahead ahead, $behind behind). Reconcile before tagging."
    }
  }
  Write-Ok "HEAD is up-to-date with origin/$defaultBranch"

  # -------------------------------------------------------------------------
  # Precondition 9: the tag does not already exist
  # -------------------------------------------------------------------------

  Write-Step "Checking for existing tag..."
  & git show-ref --tags --verify --quiet "refs/tags/$tag" 2>$null
  if ($LASTEXITCODE -eq 0) {
    Fail "Tag '$tag' already exists (local or origin).`n       To delete locally:  git tag -d $tag`n       To delete on origin: git push origin --delete $tag"
  }
  Write-Ok "tag '$tag' does not exist"

  # -------------------------------------------------------------------------
  # Precondition 10: the full pipeline passes (clean, build, test, coverage)
  # -------------------------------------------------------------------------
  # This is the gate that makes it a RELEASE build rather than just a tag. A release
  # that cannot be built from its own tag is worse than no release.

  Write-Step "Running the release pipeline (delphici-release.json: format CHECK, 10 builds, 10 test runs)..."
  if (-not (Test-Path -LiteralPath $ciConfig)) { Fail "Pipeline config not found: $ciConfig" }

  # SUPPRESSING WhatIf FOR THE PIPELINE IS LOAD-BEARING. $WhatIfPreference propagates by
  # SCOPE, not by parameter, so every nested ShouldProcess-aware cmdlet inherits it -- and
  # under -WhatIf the whole pipeline merely NARRATED ("What if: Performing the operation
  # Check (radFormatter)...") while reporting [OK] for every step and returning
  # Success = $true. Preconditions 10, 11 and 12 were all VACUOUS in a dry run: nothing
  # built, nothing ran, no artifact was regenerated, so the badge comparison below passed
  # precisely because nothing had touched the badges. Found by tools/Test-ReleaseGate.ps1,
  # which could not make the pipeline case or the stale-badge case fail until this landed.
  #
  # It has to be the VARIABLE, not a -WhatIf:$false argument: Invoke-DelphiCi declares no
  # SupportsShouldProcess of its own, so passing the parameter is a binding error -- it is
  # the cmdlets further in that read the preference. Restored in a finally so nothing after
  # this point loses its dry-run protection.
  #
  # Overriding rather than dropping -WhatIf support is deliberate: the pipeline is the one
  # expensive thing a dry run genuinely needs to do, and it is SAFE to do, because the
  # release config CHECKS formatting rather than rewriting it. What -WhatIf must still
  # suppress -- the tag, the push, the archive and the GitHub release -- is gated further
  # down and unaffected.
  $savedWhatIf = $WhatIfPreference
  try {
    $WhatIfPreference = $false
    $ci = Invoke-DelphiCi -ConfigFile $ciConfig
  } finally {
    $WhatIfPreference = $savedWhatIf
  }
  if (-not $ci.Success) {
    $failed = @($ci.Steps | Where-Object { -not $_.Success } | ForEach-Object { $_.StepName })
    Fail "The pipeline failed$(if ($failed) { " at: $($failed -join ', ')" }). Fix it before tagging."
  }
  Write-Ok "release pipeline passed (format check, 10 builds, 10 test runs, coverage)"

  # -------------------------------------------------------------------------
  # Precondition 11: the committed badges and summary match a fresh run
  # -------------------------------------------------------------------------
  # The pipeline rewrites TRACKED artifacts under assets/, and the README links both
  # badges. A stale one ships with the release advertising the wrong number.
  #
  # THREE of the four are compared, and the exclusion is specific rather than
  # cautious. CodeCoverage_Summary.md carries a "Generated by radCodeCoverage vX on
  # <date> <time>" line, so it differs on every single run -- checking it would fail
  # every release unconditionally and teach you to bypass the gate. The other three
  # carry no timestamp and are byte-stable between identical runs: measured by hashing
  # all of them across two consecutive pipeline runs, and again across one release run
  # followed by one dev-loop run, which is why both configs set the SAME summaryTitle.
  # Expect CodeCoverage_Summary.md to show as modified afterwards; that is the
  # timestamp, not staleness.
  #
  # The test badge and summary were originally excluded with the coverage summary (#37
  # item 2). That was not a reasoned exclusion -- the timestamp argument simply does not
  # apply to them.

  Write-Step "Checking the committed badges and test summary match a fresh run..."
  $freshnessPaths = @(
    'assets/coverage/coverage-badge.svg'
    'assets/test/test-badge.svg'
    'assets/test/test-summary.md'
  )
  $staleArtifacts = @($freshnessPaths | Where-Object { Invoke-Git status --porcelain -- $_ })
  if ($staleArtifacts.Count -gt 0) {
    Fail @"
$($staleArtifacts.Count) regenerated artifact(s) differ from what is committed at HEAD:

$($staleArtifacts | ForEach-Object { "         $_" } | Out-String)
       The README links the badges, so releasing now would advertise a stale number.
       Commit the regenerated files and tag the commit that results (remembering the
       hook will bump the version again).
"@
  }
  Write-Ok "committed badges and test summary match a fresh run ($($freshnessPaths.Count) checked)"

  # -------------------------------------------------------------------------
  # Precondition 12: the library compiles on every supported Delphi version
  # -------------------------------------------------------------------------
  # Invariant I-1 makes 10.4 Sydney a hard floor, and almost every CHANGELOG entry
  # claims it was verified. A release is the moment that claim becomes load-bearing.
  #
  # The DEMO is the probe, not the test project: it uses only the RTL plus the two
  # library units, whereas the test project needs DUnitX, which the portable
  # toolchains do not carry. Compiling the .dpr with DCC (not the .dproj) is what
  # makes this version-agnostic -- a .dproj is bound to the Delphi that saved it.

  if ($SkipCrossVersion) {
    Write-Warn "-SkipCrossVersion active; the 10.4 floor guarantee (I-1) is NOT being checked"
  } else {
    Write-Step "Compiling the demo across supported Delphi versions..."

    if (-not (Test-Path -LiteralPath $ToolchainRoot)) {
      Fail "Toolchain root not found: $ToolchainRoot`n       Pass -ToolchainRoot, or -SkipCrossVersion to bypass (which drops the I-1 floor check)."
    }

    foreach ($tc in $toolchains) {
      $root = Join-Path $ToolchainRoot $tc.Dir
      if (-not (Test-Path -LiteralPath $root)) {
        Fail "Toolchain missing for $($tc.Label): $root"
      }

      $outDir = Join-Path ([System.IO.Path]::GetTempPath()) ("radnt_rel_" + [guid]::NewGuid().ToString('N'))
      New-Item -ItemType Directory -Path $outDir | Out-Null
      try {
        $build = Invoke-DelphiBuild `
          -ProjectFile $demoProject `
          -Platform Win32 `
          -Configuration Release `
          -BuildEngine DCCBuild `
          -ToolchainRootDir $root `
          -NoConfig `
          -UnitSearchPath (Join-Path $root 'lib' 'win32' 'release') `
          -Namespace $rtlNamespaces `
          -ExeOutputDir $outDir `
          -DcuOutputDir (Join-Path $outDir 'dcu') `
          -WhatIf:$false   # see precondition 10 -- without this a dry run only narrates the compile

        if (-not $build.Success -or $build.Errors -gt 0) {
          Fail "Delphi $($tc.Label) failed to compile the demo (exit $($build.ExitCode), $($build.Errors) error(s)):`n$($build.Output)"
        }

        # Warnings are reported but not fatal: an older compiler can emit a hint the
        # newer one does not, and failing a release on that would be brittle.
        if ($build.Warnings -gt 0) {
          Write-Warn "Delphi $($tc.Label) compiled with $($build.Warnings) warning(s)"
        } else {
          Write-Ok "Delphi $($tc.Label)"
        }
      } finally {
        Remove-Item -Recurse -Force $outDir -ErrorAction SilentlyContinue
      }
    }

    Write-Ok "compiles on every supported version with a portable toolchain"
    Write-Host "      (13 Florence is the installed version and was covered by the pipeline above)" -ForegroundColor DarkGray
  }

  # -------------------------------------------------------------------------
  # Precondition 13: each toolchain resolves the compiler we think it does
  # -------------------------------------------------------------------------
  # #35's remaining criterion: "a future delphi-dccbuild fix does not silently change which
  # compiler is used". The hazard is real and has already happened once in reverse -- an
  # earlier delphi-dccbuild assumed the Delphi-12 layout unconditionally and could not find
  # dcc64 for 10.4 or 11 at all, which is why that ticket carried a bin\dcc64.exe workaround.
  # The fix landed, and nothing then asserted WHICH compiler the fix settled on.
  #
  # It cannot be read back from Invoke-DelphiBuild: measured, its result object carries no
  # compiler path, and neither does its information stream in any structured form. The
  # standalone delphi-dccbuild.ps1 that the module wraps DOES return compilerPath, and being
  # the same script it is the same resolver -- so asking it directly is a faithful answer
  # rather than a reimplementation of the probe order, which would be the one thing
  # guaranteed to drift.
  #
  # A one-line program keeps this honest AND cheap: a real compile exercises the real
  # resolution, and all six combinations together take well under a second (measured
  # 52-134 ms each). Both platforms, because the Win64 resolution is the era-dependent one
  # and precondition 12 above only compiles Win32.

  if ($SkipCrossVersion) {
    Write-Warn "-SkipCrossVersion active; compiler resolution is NOT being pinned (#35)"
  } else {
    Write-Step "Checking each toolchain resolves the expected compiler..."

    # Same WhatIf suppression as precondition 10, and needed for MORE reasons here: New-Item
    # and Set-Content are themselves ShouldProcess-aware, so under -WhatIf the probe
    # directory and the probe program were never created at all, and delphi-dccbuild.ps1
    # declares no SupportsShouldProcess so passing it -WhatIf:$false is a binding error.
    # Suppressing the preference covers all three in one place.
    $savedWhatIf = $WhatIfPreference
    $WhatIfPreference = $false

    $probeDir = Join-Path ([System.IO.Path]::GetTempPath()) ("radnt_cc_" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $probeDir | Out-Null
    try {
      $probeDpr = Join-Path $probeDir 'CompilerProbe.dpr'
      Set-Content -LiteralPath $probeDpr -Value "program CompilerProbe;`r`nbegin`r`nend.`r`n" -NoNewline

      foreach ($tc in $toolchains) {
        $root = Join-Path $ToolchainRoot $tc.Dir
        foreach ($plat in @('Win32', 'Win64')) {
          $expectedRel = $tc.Compilers[$plat]
          $expected    = Join-Path $root $expectedRel
          $probeOut    = Join-Path $probeDir "$($tc.Dir)-$plat"

          $probe = & $dccBuildScript `
            -RootDir $root -ProjectFile $probeDpr -Platform $plat -Config Release -NoConfig `
            -UnitSearchPath (Join-Path $root "lib\$($plat.ToLower())\release") `
            -Namespace ($rtlNamespaces -join ';') `
            -ExeOutputDir $probeOut -DcuOutputDir (Join-Path $probeOut 'dcu') 6>$null

          # The INPUT is asserted before the property, so a changed result shape fails loudly
          # instead of comparing against an empty string and passing.
          if (-not $probe -or -not $probe.compilerPath) {
            Fail "Could not read compilerPath for $($tc.Label) $plat. delphi-dccbuild's result shape may have changed; this check cannot be trusted until it is updated."
          }
          if ($probe.compilerPath -ne $expected) {
            Fail @"
$($tc.Label) $plat resolved an unexpected compiler.

         expected: $expected
         actual  : $($probe.compilerPath)

       delphi-dccbuild decides this by probing, and the probe order has changed before. If
       the new path is correct, update the Compilers map near the top of this script -- do
       not just widen the check.
"@
          }
          Write-Ok "$($tc.Label) $plat -> $expectedRel"
        }
      }
    } finally {
      Remove-Item -Recurse -Force $probeDir -ErrorAction SilentlyContinue
      $WhatIfPreference = $savedWhatIf
    }

    Write-Ok "every toolchain resolves the pinned compiler"
  }

  # -------------------------------------------------------------------------
  # All preconditions passed -- confirm, tag, push, release
  # -------------------------------------------------------------------------

  $tagMsg = "Release $tag"

  Write-Host ""
  Write-Host "All checks passed." -ForegroundColor Green
  Write-Host ""
  Write-Host "Release notes (from CHANGELOG.md):" -ForegroundColor DarkGray
  $releaseNotes -split "`n" | ForEach-Object { Write-Host "  | $_" -ForegroundColor DarkGray }
  Write-Host ""

  if ($PSCmdlet.ShouldProcess(
        "origin  (tag: $tag  message: '$tagMsg')",
        "Create signed tag, push, and create the GitHub release")) {

    $notesFile   = Join-Path ([System.IO.Path]::GetTempPath()) "radnt-notes-$Version.md"
    $archiveFile = Join-Path ([System.IO.Path]::GetTempPath()) $archiveName
    $pushed = $false

    try {
      Set-Content -LiteralPath $notesFile -Value $releaseNotes -Encoding utf8

      Write-Step "Creating signed tag $tag..."
      Invoke-Git tag -s $tag -m $tagMsg
      Write-Ok "tag created"

      Write-Step "Pushing tag to origin..."
      Invoke-Git push origin $tag | Out-Null
      $pushed = $true
      Write-Ok "tag pushed"

      # ---------------------------------------------------------------------
      # Build the consumer-facing source archive FROM THE TAG
      # ---------------------------------------------------------------------
      # git archive, not Compress-Archive over the working tree: this reads the
      # tagged commit, so the archive matches the tag by construction rather than by
      # assuming the tree is clean. It must run after the tag exists.
      #
      # GitHub's own auto-generated archives hold the whole repository -- the DUnitX
      # test project, the demo, tools, brand assets, coverage artifacts. This one
      # holds only what the README's install step asks you to add to a search path.
      #
      # Note: git archive honours `export-ignore` in .gitattributes. None is set
      # today; adding one later would silently change what ships here.

      # --output= rather than -o: Invoke-Git has CmdletBinding, so PowerShell tries to
      # bind a bare -o as a common parameter and fails with "ambiguous: -OutVariable,
      # -OutBuffer" before git ever sees it. git's long form sidesteps the parser.
      # Splatted as a flat array: passing $archivePaths as one argument binds it to
      # Invoke-Git's [string[]] ValueFromRemainingArguments parameter as a SINGLE
      # joined string, and git then reports pathspec 'source LICENSE README.md' did
      # not match any files. Splatting makes each element its own argument.
      Write-Step "Building $archiveName from the tag..."
      Remove-Item -LiteralPath $archiveFile -ErrorAction SilentlyContinue
      $archiveArgs = @('archive', '--format=zip', "--output=$archiveFile", $tag) + $archivePaths
      Invoke-Git @archiveArgs | Out-Null

      if (-not (Test-Path -LiteralPath $archiveFile)) {
        Fail "git archive produced no file at $archiveFile."
      }

      # Assert the contents. A wrong path argument yields an EMPTY zip, and
      # gh release create would attach it without complaint -- publishing a release
      # whose only focused asset is useless.
      Add-Type -AssemblyName System.IO.Compression.FileSystem
      $zip = [System.IO.Compression.ZipFile]::OpenRead($archiveFile)
      try {
        $entries = @($zip.Entries | ForEach-Object { $_.FullName })
      } finally {
        $zip.Dispose()
      }

      $missing = @($archiveExpected | Where-Object { $entries -notcontains $_ })
      if ($missing.Count -gt 0) {
        Fail "The archive is missing expected entries: $($missing -join ', ')`n       It contains: $(if ($entries) { $entries -join ', ' } else { '(nothing)' })"
      }
      Write-Ok "archive contains all $($archiveExpected.Count) expected entries"

      Write-Step "Creating the GitHub release..."
      & gh release create $tag --title $tag --notes-file $notesFile $archiveFile
      if ($LASTEXITCODE -ne 0) { Fail "gh release create failed (exit $LASTEXITCODE)." }
      Write-Ok "GitHub release created with $archiveName attached"

      Write-Host ""
      Write-Host "Released: $tag" -ForegroundColor Green
      Write-Host ""

    } catch {

      Write-Host ""
      Write-Host "ERROR: tag, push or release failed." -ForegroundColor Red
      Write-Host $_ -ForegroundColor DarkRed
      Write-Host ""
      Write-Host "Partial failure -- check the state and clean up if needed:" -ForegroundColor Yellow

      & git show-ref --tags --verify --quiet "refs/tags/$tag" 2>$null
      if ($LASTEXITCODE -eq 0) {
        Write-Host "  Local tag exists. To remove it:" -ForegroundColor Yellow
        Write-Host "    git tag -d $tag" -ForegroundColor Yellow
      }
      if ($pushed) {
        Write-Host "  The tag WAS pushed. To remove it from origin:" -ForegroundColor Yellow
        Write-Host "    git push origin --delete $tag" -ForegroundColor Yellow
        Write-Host "  Or keep it and create the release by hand:" -ForegroundColor Yellow
        if (Test-Path -LiteralPath $archiveFile) {
          Write-Host "    gh release create $tag --title $tag --notes-file `"$notesFile`" `"$archiveFile`"" -ForegroundColor Yellow
          Write-Host "  (the archive was built and is kept at the path above)" -ForegroundColor Yellow
        } else {
          Write-Host "    gh release create $tag --title $tag --notes-file `"$notesFile`"" -ForegroundColor Yellow
          Write-Host "  The archive was NOT built. To produce it:" -ForegroundColor Yellow
          Write-Host "    git archive --format=zip --output=`"$archiveFile`" $tag $($archivePaths -join ' ')" -ForegroundColor Yellow
        }
      } else {
        Write-Host "  Verify origin has no partial push:" -ForegroundColor Yellow
        Write-Host "    git ls-remote --tags origin refs/tags/$tag" -ForegroundColor Yellow
      }
      Write-Host ""
      throw

    } finally {
      # Kept when a push succeeded but a later step failed: the recovery text above
      # points at both files so the release can be finished by hand.
      if (-not $pushed) {
        Remove-Item -LiteralPath $notesFile   -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $archiveFile -ErrorAction SilentlyContinue
      }
    }

  } else {
    Write-Host "  WhatIf: would create a signed tag, push it, build the source archive, and create the GitHub release" -ForegroundColor Yellow
    Write-Host "    Tag     : $tag" -ForegroundColor Yellow
    Write-Host "    Message : $tagMsg" -ForegroundColor Yellow
    Write-Host "    Notes   : the '## v$Version' section of CHANGELOG.md, shown above" -ForegroundColor Yellow
    Write-Host "    Archive : $archiveName" -ForegroundColor Yellow
    foreach ($e in $archiveExpected) {
      Write-Host "              $e" -ForegroundColor Yellow
    }
    Write-Host ""
  }

} finally {
  Pop-Location
}
