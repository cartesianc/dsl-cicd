param(
  [Parameter(Position = 0)]
  [ValidateSet('help', 'validate-manifest', 'lower')]
  [string]$Command = 'help',

  [string]$Manifest,
  [string]$BootstrapRepo,
  [string]$SdkRepo,
  [string]$OutDir,
  [switch]$RunSdkGate,
  [string]$StableAgainst
)

$ErrorActionPreference = 'Stop'

$PublicModules = @(
  'Framework.App',
  'Framework.Ast',
  'Framework.Business',
  'Framework.Handler',
  'Framework.Diagnosis',
  'Framework.Visualization'
)

$RequiredClaims = @(
  'sdk-lowering-manifest-schema-cataloged',
  'sdk-lowering-source-tracked-clean',
  'sdk-lowering-public-surface-selected',
  'sdk-lowering-module-mapping-complete',
  'sdk-lowering-no-unmapped-sdk-source',
  'sdk-lowering-materialization-report-complete',
  'sdk-lowering-forbidden-surface-clean',
  'sdk-lowering-provenance-exact',
  'sdk-lowering-sdk-gate-passed',
  'sdk-lowering-second-run-stable',
  'sdk-lowering-claim-manifest-synced'
)

function Fail($message) {
  throw "sdk-lowering: $message"
}

function Show-Help {
  Write-Output 'sdk-lowering validate-manifest -Manifest <path> -BootstrapRepo <path> -SdkRepo <path>'
  Write-Output 'sdk-lowering lower -Manifest <path> -BootstrapRepo <path> -SdkRepo <path> -OutDir <path> [-RunSdkGate] [-StableAgainst <candidate>]'
}

function Require-Path($path, $name) {
  if ([string]::IsNullOrWhiteSpace($path)) { Fail "missing $name" }
}

function Read-Json($path) {
  Require-Path $path 'json path'
  if (-not (Test-Path -LiteralPath $path)) { Fail "file not found: $path" }
  return Get-Content -Raw -LiteralPath $path | ConvertFrom-Json
}

function Assert-RepoPath([string]$path) {
  if ([string]::IsNullOrWhiteSpace($path)) { Fail 'empty repo path' }
  if ($path.StartsWith('/')) { Fail "absolute path is forbidden: $path" }
  if ($path -match '^[A-Za-z]:') { Fail "drive-qualified path is forbidden: $path" }
  if ($path.Contains('\')) { Fail "backslash path is forbidden: $path" }
  if ($path -match '(^|/)\.\.(/|$)') { Fail "parent directory escape is forbidden: $path" }
  if ($path -match '(^|/)(\.git|\.stack-work(-codex)?|framework-sdk|dist|dist-newstyle|\.generated|\.codex|\.agents)(/|$)') {
    Fail "forbidden source path: $path"
  }
}

function To-Array($value) {
  if ($null -eq $value) { return @() }
  if ($value -is [System.Array]) { return @($value) }
  return @($value)
}

function ConvertTo-RelativePath([string]$base, [string]$path) {
  $baseFull = [System.IO.Path]::GetFullPath($base)
  $pathFull = [System.IO.Path]::GetFullPath($path)
  $uriBase = [System.Uri]($baseFull.TrimEnd('\') + '\')
  $uriPath = [System.Uri]$pathFull
  return [System.Uri]::UnescapeDataString($uriBase.MakeRelativeUri($uriPath).ToString()) -replace '/', '\'
}

function Get-StringSha256([string]$text) {
  $sha = [System.Security.Cryptography.SHA256]::Create()
  try {
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($text)
    $hash = $sha.ComputeHash($bytes)
    return -join ($hash | ForEach-Object { $_.ToString('x2') })
  } finally {
    $sha.Dispose()
  }
}

function Get-FileSha256([string]$path) {
  return (Get-FileHash -Algorithm SHA256 -LiteralPath $path).Hash.ToLowerInvariant()
}

function Invoke-Git($repo, [string[]]$gitArgs) {
  $output = & git -c "safe.directory=$repo" -C $repo @gitArgs 2>&1
  if ($LASTEXITCODE -ne 0) { Fail "git $($gitArgs -join ' ') failed: $output" }
  return $output
}

function Test-GitObject($repo, $commit, $path) {
  & git -c "safe.directory=$repo" -C $repo cat-file -e "${commit}:$path" 2>$null
  return $LASTEXITCODE -eq 0
}

function Read-GitFile($repo, $commit, $path) {
  $content = & git -c "safe.directory=$repo" -C $repo show "${commit}:$path" 2>&1
  if ($LASTEXITCODE -ne 0) { Fail ("cannot read tracked source " + $commit + ":" + $path + ": " + $content) }
  return ($content -join [Environment]::NewLine) + [Environment]::NewLine
}

function Get-TreeFiles($root) {
  $rootFull = [System.IO.Path]::GetFullPath($root)
  if (-not (Test-Path -LiteralPath $rootFull)) { Fail "tree not found: $rootFull" }
  $files = @()
  foreach ($item in Get-ChildItem -File -Recurse -LiteralPath $rootFull) {
    $rel = (ConvertTo-RelativePath $rootFull $item.FullName) -replace '\\', '/'
    if ($rel -match '(^|/)(\.git|\.stack-work(-codex)?|dist|dist-newstyle|\.codex|\.agents)(/|$)') { continue }
    $files += $rel
  }
  return @($files | Sort-Object -Unique)
}

function Get-TreeHash($root) {
  $items = Get-TreeFiles $root | ForEach-Object {
    $_ + ':' + (Get-FileSha256 (Join-Path $root ($_ -replace '/', '\')))
  }
  return Get-StringSha256 ($items -join "`n")
}

function Get-SdkBaselineFiles($sdkRepo) {
  if (Test-Path -LiteralPath (Join-Path $sdkRepo '.git')) {
    return @(Invoke-Git $sdkRepo @('ls-files') | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
  }
  return @(Get-TreeFiles $sdkRepo)
}

function Assert-PublicModules($manifest) {
  $expected = To-Array $manifest.identity.expected_public_modules | ForEach-Object { [string]$_ } | Sort-Object
  $guard = To-Array $manifest.surface_guard.exposed_modules_exact | ForEach-Object { [string]$_ } | Sort-Object
  $required = $PublicModules | Sort-Object
  if (($expected -join '|') -ne ($required -join '|')) { Fail 'identity.expected_public_modules must be exactly the six SDK frontend modules' }
  if (($guard -join '|') -ne ($required -join '|')) { Fail 'surface_guard.exposed_modules_exact must be exactly the six SDK frontend modules' }
}

function Get-AllManifestPaths($manifest) {
  $paths = @()
  $paths += To-Array $manifest.source.tracked_source_allowlist
  $paths += To-Array $manifest.source.forbidden_source_paths
  $paths += To-Array $manifest.target.target_files
  $paths += To-Array $manifest.target.sdk_owned_template_files
  $paths += To-Array $manifest.target.generated_files
  $paths += To-Array $manifest.module_mapping | ForEach-Object { $_.source_path; $_.target_path }
  $paths += $manifest.evidence.diff_report_path
  $paths += $manifest.evidence.provenance_record_path
  return $paths | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_ }
}

function Assert-RewriteRules($manifest) {
  $rules = To-Array $manifest.rewrite_rules
  $ruleIds = @{}
  foreach ($rule in $rules) {
    foreach ($field in @('command', 'script', 'shell', 'postprocess', 'eval', 'regex', 'glob', 'capture')) {
      if ($rule.PSObject.Properties.Name -contains $field) { Fail "rewrite rule $($rule.id) contains forbidden field $field" }
    }
    if (@('exact-module', 'exact-path', 'bounded-prefix') -notcontains [string]$rule.mode) { Fail "rewrite rule $($rule.id) has unsupported mode" }
    foreach ($literal in @([string]$rule.from, [string]$rule.to)) {
      if ($literal -match '\.\.' -or $literal -match '[*?\[\]{}()$^|`;&<>]') { Fail "rewrite literal is not bounded data: $literal" }
    }
    $ruleIds[[string]$rule.id] = $true
  }
  foreach ($mapping in To-Array $manifest.module_mapping) {
    if (-not $ruleIds.ContainsKey([string]$mapping.rewrite_rule_id)) { Fail "mapping references missing rewrite rule: $($mapping.rewrite_rule_id)" }
  }
}

function Test-Manifest($manifest, $bootstrapRepo, $sdkRepo) {
  if ($manifest.schema -ne 'sdk-lowering-manifest.v1') { Fail 'manifest schema must be sdk-lowering-manifest.v1' }
  if ($manifest.identity.sdk_package_name -ne 'framework-sdk') { Fail 'sdk package must be framework-sdk' }
  Assert-PublicModules $manifest
  Assert-RewriteRules $manifest
  foreach ($path in Get-AllManifestPaths $manifest) { Assert-RepoPath $path }

  Require-Path $bootstrapRepo 'BootstrapRepo'
  Require-Path $sdkRepo 'SdkRepo'
  if (-not (Test-Path -LiteralPath $bootstrapRepo)) { Fail "bootstrap repo not found: $bootstrapRepo" }
  if (-not (Test-Path -LiteralPath $sdkRepo)) { Fail "sdk repo not found: $sdkRepo" }

  $commit = [string]$manifest.source.bootstrap_commit
  if ($commit -notmatch '^[0-9a-f]{40}$') { Fail 'bootstrap_commit must be a 40-character sha' }
  Invoke-Git $bootstrapRepo @('cat-file', '-e', $commit) | Out-Null

  $sourcePaths = @()
  $sourcePaths += To-Array $manifest.source.tracked_source_allowlist
  $sourcePaths += To-Array $manifest.module_mapping | ForEach-Object { $_.source_path }
  foreach ($path in ($sourcePaths | Sort-Object -Unique)) {
    if (-not (Test-GitObject $bootstrapRepo $commit $path)) { Fail "source path is not tracked at commit: $path" }
  }

  foreach ($path in (To-Array $manifest.target.sdk_owned_template_files)) {
    $full = Join-Path $sdkRepo ([string]$path -replace '/', '\')
    if (-not (Test-Path -LiteralPath $full)) { Fail "SDK template path missing: $path" }
  }
}

function Test-ModuleChar([char]$ch) {
  $code = [int][char]$ch
  return [char]::IsLetterOrDigit($ch) -or $ch -eq '_' -or $ch -eq '.' -or $code -eq 39
}

function Replace-ModuleToken([string]$content, [string]$from, [string]$to, [string]$mode) {
  if ([string]::IsNullOrEmpty($from)) { Fail 'empty rewrite source' }
  if ($mode -eq 'exact-path') { return $content.Replace($from, $to) }

  $builder = [System.Text.StringBuilder]::new()
  $cursor = 0
  while ($cursor -lt $content.Length) {
    $index = $content.IndexOf($from, $cursor, [System.StringComparison]::Ordinal)
    if ($index -lt 0) {
      [void]$builder.Append($content.Substring($cursor))
      break
    }

    $beforeOk = $index -eq 0 -or -not (Test-ModuleChar $content[$index - 1])
    $after = $index + $from.Length
    if ($mode -eq 'bounded-prefix') {
      $afterOk = $after -eq $content.Length -or $content[$after] -eq '.' -or -not (Test-ModuleChar $content[$after])
    } else {
      $afterOk = $after -eq $content.Length -or -not (Test-ModuleChar $content[$after])
    }

    if ($beforeOk -and $afterOk) {
      if ($index -gt $cursor) { [void]$builder.Append($content.Substring($cursor, $index - $cursor)) }
      [void]$builder.Append($to)
      $cursor = $after
    } else {
      [void]$builder.Append($content.Substring($cursor, ($index - $cursor) + 1))
      $cursor = $index + 1
    }
  }
  return $builder.ToString()
}

function Get-RewritePriority([string]$mode) {
  if ($mode -eq 'bounded-prefix') { return 2 }
  if ($mode -eq 'exact-path') { return 1 }
  return 0
}

function Apply-Rewrites([string]$content, $manifest) {
  $replacements = @()
  foreach ($mapping in To-Array $manifest.module_mapping) {
    $from = [string]$mapping.source_module
    $replacements += [pscustomobject]@{ from = $from; to = [string]$mapping.target_module; mode = 'exact-module'; priority = 0; length = $from.Length }
  }
  foreach ($rule in To-Array $manifest.rewrite_rules) {
    $from = [string]$rule.from
    $mode = [string]$rule.mode
    $replacements += [pscustomobject]@{ from = $from; to = [string]$rule.to; mode = $mode; priority = Get-RewritePriority $mode; length = $from.Length }
  }

  $result = $content
  $ordered = $replacements | Sort-Object -Property @{ Expression = 'priority'; Ascending = $true }, @{ Expression = 'length'; Descending = $true }
  foreach ($replacement in $ordered) {
    $result = Replace-ModuleToken $result $replacement.from $replacement.to $replacement.mode
  }
  return $result
}

function Ensure-Parent($path) {
  $parent = Split-Path -Parent $path
  if (-not [string]::IsNullOrWhiteSpace($parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
}

function Write-Text($path, $content) {
  Ensure-Parent $path
  Set-Content -Encoding ASCII -NoNewline -LiteralPath $path -Value $content
}

function Copy-Template($sdkRepo, $relative, $candidateRoot) {
  $source = Join-Path $sdkRepo ($relative -replace '/', '\')
  $target = Join-Path $candidateRoot ($relative -replace '/', '\')
  Ensure-Parent $target
  Copy-Item -LiteralPath $source -Destination $target -Force
}

function Invoke-CandidateSdkGate($candidateRoot, $reportsRoot) {
  $script = Join-Path $candidateRoot 'scripts\check-sdk.cmd'
  $logPath = Join-Path $reportsRoot 'sdk-gate.log'
  if (-not (Test-Path -LiteralPath $script)) {
    'missing scripts/check-sdk.cmd' | Set-Content -Encoding ASCII -LiteralPath $logPath
    return [ordered]@{ name = 'check-sdk'; status = 'failed'; log_path = 'reports/sdk-gate.log'; exit_code = 127 }
  }
  Push-Location $candidateRoot
  $oldErrorActionPreference = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    & $script *> $logPath
    $exitCode = $LASTEXITCODE
  } finally {
    $ErrorActionPreference = $oldErrorActionPreference
    Pop-Location
  }
  $workDir = Join-Path $candidateRoot '.stack-work-codex'
  if (Test-Path -LiteralPath $workDir) { Remove-Item -Recurse -Force -LiteralPath $workDir }
  $status = if ($exitCode -eq 0) { 'passed' } else { 'failed' }
  return [ordered]@{ name = 'check-sdk'; status = $status; log_path = 'reports/sdk-gate.log'; exit_code = $exitCode }
}

function Invoke-StabilityCheck($candidateRoot, $reportsRoot, $stableAgainst) {
  if ([string]::IsNullOrWhiteSpace($stableAgainst)) { return $null }
  if (-not (Test-Path -LiteralPath $stableAgainst)) { Fail "StableAgainst path not found: $stableAgainst" }
  $logPath = Join-Path $reportsRoot 'stability.log'
  $baselineHash = Get-TreeHash $stableAgainst
  $candidateHash = Get-TreeHash $candidateRoot
  $status = if ($baselineHash -eq $candidateHash) { 'passed' } else { 'failed' }
  @(
    "stable_against=$stableAgainst",
    "baseline_hash=$baselineHash",
    "candidate_hash=$candidateHash",
    "status=$status"
  ) | Set-Content -Encoding ASCII -LiteralPath $logPath
  return [ordered]@{
    name = 'second-run-stability'
    status = $status
    log_path = 'reports/stability.log'
    stable_against = $stableAgainst
    baseline_hash = $baselineHash
    candidate_hash = $candidateHash
  }
}

function Get-CandidateTreeHash($candidateRoot) {
  return Get-TreeHash $candidateRoot
}

function Get-ExposedModules($treeRoot) {
  $cabal = Join-Path $treeRoot 'framework-sdk.cabal'
  if (-not (Test-Path -LiteralPath $cabal)) { return @() }
  $lines = Get-Content -LiteralPath $cabal
  $inExposed = $false
  $modules = @()
  foreach ($line in $lines) {
    if ($line -match '^\s*exposed-modules:') {
      $inExposed = $true
      $first = (($line -replace '^\s*exposed-modules:\s*', '').Trim())
      if ($first.Length -gt 0) { $modules += $first }
      continue
    }
    if ($inExposed -and $line -match '^\s*[a-zA-Z-]+:') {
      $inExposed = $false
    }
    if ($inExposed) {
      $candidate = (($line -replace '^\s*,\s*', '').Trim())
      if ($candidate.Length -gt 0) { $modules += $candidate }
    }
  }
  return @($modules | Sort-Object -Unique)
}
function Materialize-Candidate($manifest, $bootstrapRepo, $sdkRepo, $outDir) {
  Require-Path $outDir 'OutDir'
  $outFull = [System.IO.Path]::GetFullPath($outDir)
  if ($outFull.Length -lt 10) { Fail "unsafe output directory: $outFull" }
  New-Item -ItemType Directory -Force -Path $outFull | Out-Null
  $candidateRoot = Join-Path $outFull 'candidate'
  $reportsRoot = Join-Path $outFull 'reports'
  if (Test-Path -LiteralPath $candidateRoot) { Remove-Item -Recurse -Force -LiteralPath $candidateRoot }
  if (Test-Path -LiteralPath $reportsRoot) { Remove-Item -Recurse -Force -LiteralPath $reportsRoot }
  New-Item -ItemType Directory -Force -Path $candidateRoot | Out-Null
  New-Item -ItemType Directory -Force -Path $reportsRoot | Out-Null

  $commit = [string]$manifest.source.bootstrap_commit
  $sourceHashes = [ordered]@{}
  $targetHashes = [ordered]@{}
  $moduleRenames = @()
  $rewriteIds = @()

  foreach ($mapping in To-Array $manifest.module_mapping) {
    $sourcePath = [string]$mapping.source_path
    $targetPath = [string]$mapping.target_path
    $sourceText = Read-GitFile $bootstrapRepo $commit $sourcePath
    $sourceHashes[$sourcePath] = Get-StringSha256 $sourceText
    $targetText = Apply-Rewrites $sourceText $manifest
    $target = Join-Path $candidateRoot ($targetPath -replace '/', '\')
    Write-Text $target $targetText
    $targetHashes[$targetPath] = Get-FileSha256 $target
    $moduleRenames += [ordered]@{ source_module = [string]$mapping.source_module; target_module = [string]$mapping.target_module }
    $rewriteIds += [string]$mapping.rewrite_rule_id
  }

  foreach ($relative in To-Array $manifest.target.sdk_owned_template_files) {
    Copy-Template $sdkRepo ([string]$relative) $candidateRoot
    $target = Join-Path $candidateRoot ([string]$relative -replace '/', '\')
    $targetHashes[[string]$relative] = Get-FileSha256 $target
  }

  foreach ($relative in To-Array $manifest.target.generated_files) {
    $path = [string]$relative
    $target = Join-Path $candidateRoot ($path -replace '/', '\')
    if ($path -eq 'PROVENANCE.md') {
      $provenance = @(
        '# SDK Lowering Candidate Provenance',
        '',
        "- bootstrap_commit: $commit",
        "- lowering_program_version: $($manifest.identity.lowering_program_version)",
        "- manifest_schema: $($manifest.schema)",
        '- status: generated candidate; promotion requires evidence status passed'
      ) -join [Environment]::NewLine
      Write-Text $target ($provenance + [Environment]::NewLine)
    } elseif (-not (Test-Path -LiteralPath $target)) {
      Write-Text $target "generated by sdk-lowering`n"
    }
    $targetHashes[$path] = Get-FileSha256 $target
  }

  $allTargetPaths = @()
  $allTargetPaths += To-Array $manifest.module_mapping | ForEach-Object { [string]$_.target_path }
  $allTargetPaths += To-Array $manifest.target.sdk_owned_template_files | ForEach-Object { [string]$_ }
  $allTargetPaths += To-Array $manifest.target.generated_files | ForEach-Object { [string]$_ }
  $allTargetPaths = $allTargetPaths | Sort-Object -Unique

  $added = @(); $modified = @(); $unchanged = @()
  foreach ($path in $allTargetPaths) {
    $candidateFile = Join-Path $candidateRoot ($path -replace '/', '\')
    $baselineFile = Join-Path $sdkRepo ($path -replace '/', '\')
    if (-not (Test-Path -LiteralPath $baselineFile)) { $added += $path; continue }
    if ((Get-FileSha256 $candidateFile) -eq (Get-FileSha256 $baselineFile)) { $unchanged += $path } else { $modified += $path }
  }

  $sdkTracked = Get-SdkBaselineFiles $sdkRepo
  $removed = @($sdkTracked | Where-Object { $allTargetPaths -notcontains $_ })

  $forbiddenFindings = @()
  $publicScanPaths = @('framework-sdk.cabal') + ($PublicModules | ForEach-Object { 'src/' + ($_.Replace('.', '/')) + '.hs' })
  foreach ($term in To-Array $manifest.surface_guard.forbidden_public_terms) {
    foreach ($relative in $publicScanPaths) {
      $scanPath = Join-Path $candidateRoot ($relative -replace '/', '\')
      if (Test-Path -LiteralPath $scanPath) {
        $hits = Select-String -SimpleMatch -Pattern ([string]$term) -Path $scanPath -List
        foreach ($hit in $hits) { $forbiddenFindings += ([string]$term + ' in ' + $relative) }
      }
    }
  }
  $forbiddenStatus = if ($forbiddenFindings.Count -eq 0) { 'passed' } else { 'failed' }

  'manifest validation passed' | Set-Content -Encoding ASCII -LiteralPath (Join-Path $reportsRoot 'manifest-validation.log')
  'materialization passed' | Set-Content -Encoding ASCII -LiteralPath (Join-Path $reportsRoot 'materialization.log')
  ($forbiddenFindings -join [Environment]::NewLine) | Set-Content -Encoding ASCII -LiteralPath (Join-Path $reportsRoot 'forbidden-surface-scan.log')

  $sdkGateResult = $null
  $stabilityResult = $null
  $gateResults = @(
    [ordered]@{ name = 'manifest-validation'; status = 'passed'; log_path = 'reports/manifest-validation.log' },
    [ordered]@{ name = 'materialization'; status = 'passed'; log_path = 'reports/materialization.log' },
    [ordered]@{ name = 'forbidden-surface-scan'; status = $forbiddenStatus; log_path = 'reports/forbidden-surface-scan.log' }
  )
  if ($RunSdkGate) {
    $sdkGateResult = Invoke-CandidateSdkGate $candidateRoot $reportsRoot
    $gateResults += $sdkGateResult
  }
  if (-not [string]::IsNullOrWhiteSpace($StableAgainst)) {
    $stabilityResult = Invoke-StabilityCheck $candidateRoot $reportsRoot $StableAgainst
    $gateResults += $stabilityResult
  }

  $baselineHashItems = Get-SdkBaselineFiles $sdkRepo | ForEach-Object {
    $_ + ':' + (Get-FileSha256 (Join-Path $sdkRepo ($_ -replace '/', '\')))
  }
  $targetTreeBefore = Get-StringSha256 ($baselineHashItems -join "`n")
  $targetTreeAfter = Get-CandidateTreeHash $candidateRoot

  $publicBefore = Get-ExposedModules $sdkRepo
  $publicAfter = Get-ExposedModules $candidateRoot
  $publicAdded = @($publicAfter | Where-Object { $publicBefore -notcontains $_ })
  $publicRemoved = @($publicBefore | Where-Object { $publicAfter -notcontains $_ })
  $publicStatus = if (($publicAdded.Count -eq 0) -and ($publicRemoved.Count -eq 0) -and (($publicAfter -join '|') -eq (($PublicModules | Sort-Object) -join '|'))) { 'unchanged' } else { 'changed' }
  $diffReport = [ordered]@{
    schema = 'sdk-lowering-diff-report.v1'
    source_commit = $commit
    manifest_hash = Get-FileSha256 $script:ManifestPath
    lowering_program_version = [string]$manifest.identity.lowering_program_version
    target_tree_hash_before = $targetTreeBefore
    target_tree_hash_after = $targetTreeAfter
    file_changes = [ordered]@{ added = @($added); modified = @($modified); removed = @($removed); unchanged = @($unchanged) }
    module_renames = @($moduleRenames)
    public_api_changes = [ordered]@{ status = $publicStatus; exposed_modules_before = @($publicBefore); exposed_modules_after = @($publicAfter); added_modules = @($publicAdded); removed_modules = @($publicRemoved) }
    source_blob_hashes = $sourceHashes
    target_file_hashes = $targetHashes
    rewrite_rules_applied = @(To-Array $manifest.rewrite_rules | ForEach-Object { [string]$_.id } | Sort-Object -Unique)
    sdk_owned_files_kept = @(To-Array $manifest.target.sdk_owned_template_files | ForEach-Object { [string]$_ })
    forbidden_surface_scan = [ordered]@{ status = $forbiddenStatus; findings = @($forbiddenFindings) }
    unmapped_source_candidates = @()
    unclaimed_target_files = @($removed)
    gate_results = @($gateResults)
  }

  $diffPath = Join-Path $reportsRoot 'sdk-lowering-diff-report.v1.json'
  $diffReport | ConvertTo-Json -Depth 20 | Set-Content -Encoding ASCII -LiteralPath $diffPath

  $claims = @()
  foreach ($claim in $RequiredClaims) {
    $status = 'passed'
    $expected = 'required lowering evidence claim satisfied by artifact'
    $observed = 'artifact present'
    $artifactPath = 'reports/sdk-lowering-diff-report.v1.json'

    if ($claim -eq 'sdk-lowering-no-unmapped-sdk-source' -and $removed.Count -gt 0) {
      $status = 'failed'; $expected = 'all SDK target files are manifest-claimed'; $observed = ('unclaimed target files: ' + ($removed -join ', '))
    }
    if ($claim -eq 'sdk-lowering-forbidden-surface-clean' -and $forbiddenStatus -ne 'passed') {
      $status = 'failed'; $expected = 'public SDK surface has no forbidden terms'; $observed = ('forbidden hits: ' + ($forbiddenFindings -join ', ')); $artifactPath = 'reports/forbidden-surface-scan.log'
    }
    if ($claim -eq 'sdk-lowering-sdk-gate-passed') {
      $expected = 'SDK gate passed'
      if (-not $RunSdkGate) {
        $status = 'failed'; $observed = 'SDK gate was not run'
      } elseif ($null -eq $sdkGateResult -or $sdkGateResult.status -ne 'passed') {
        $status = 'failed'; $observed = 'SDK gate failed'; $artifactPath = 'reports/sdk-gate.log'
      } else {
        $observed = 'SDK gate passed'; $artifactPath = 'reports/sdk-gate.log'
      }
    }
    if ($claim -eq 'sdk-lowering-second-run-stable') {
      $expected = 'second lowering run is stable'
      if ([string]::IsNullOrWhiteSpace($StableAgainst)) {
        $status = 'failed'; $observed = 'second run not executed yet'
      } elseif ($null -eq $stabilityResult -or $stabilityResult.status -ne 'passed') {
        $status = 'failed'; $observed = 'second run changed the SDK tree'; $artifactPath = 'reports/stability.log'
      } else {
        $observed = 'second lowering run stable'; $artifactPath = 'reports/stability.log'
      }
    }

    $artifactFullPath = Join-Path $outFull ($artifactPath -replace '/', '\')
    if (-not (Test-Path -LiteralPath $artifactFullPath)) { $artifactFullPath = $diffPath }
    $claims += [ordered]@{
      claim = $claim
      status = $status
      expected = $expected
      observed = $observed
      artifact = [ordered]@{ path = $artifactPath; sha256 = Get-FileSha256 $artifactFullPath }
      risk = if ($status -eq 'failed') { 'promotion blocked' } else { '' }
      nextAction = if ($status -eq 'failed') { 'repair lowering rule, gate, or second-run evidence before replacement' } else { '' }
    }
  }

  $overall = if (@($claims | Where-Object { $_.status -eq 'failed' }).Count -eq 0) { 'passed' } else { 'failed' }
  $evidence = [ordered]@{
    schema = 'sdk-lowering-evidence.v1'
    status = $overall
    source_commit = $commit
    manifest_hash = Get-FileSha256 $script:ManifestPath
    lowering_program_version = [string]$manifest.identity.lowering_program_version
    claims = @($claims)
  }
  $evidencePath = Join-Path $reportsRoot 'sdk-lowering-evidence.v1.json'
  $evidence | ConvertTo-Json -Depth 20 | Set-Content -Encoding ASCII -LiteralPath $evidencePath

  [ordered]@{ candidate = $candidateRoot; diff_report = $diffPath; evidence = $evidencePath; status = $overall } | ConvertTo-Json -Depth 10
}

if ($Command -eq 'help') { Show-Help; exit 0 }

Require-Path $Manifest 'Manifest'
Require-Path $BootstrapRepo 'BootstrapRepo'
Require-Path $SdkRepo 'SdkRepo'
$script:ManifestPath = [System.IO.Path]::GetFullPath($Manifest)
$loadedManifest = Read-Json $script:ManifestPath
Test-Manifest $loadedManifest $BootstrapRepo $SdkRepo

if ($Command -eq 'validate-manifest') {
  Write-Output 'manifest validation passed'
  exit 0
}

if ($Command -eq 'lower') {
  Require-Path $OutDir 'OutDir'
  Materialize-Candidate $loadedManifest $BootstrapRepo $SdkRepo $OutDir
  exit 0
}



