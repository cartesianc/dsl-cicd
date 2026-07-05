$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)

Push-Location $root
try {
  Write-Output "self-host> stack --work-dir .stack-work-codex build"
  stack --work-dir .stack-work-codex build
  if ($LASTEXITCODE -ne 0) { throw "stack build failed with exit code $LASTEXITCODE" }

  Write-Output "self-host> stack --work-dir .stack-work-codex exec dsl-cicd-sdk-lowering-plan"
  $output = & stack --work-dir .stack-work-codex exec dsl-cicd-sdk-lowering-plan 2>&1
  $exitCode = $LASTEXITCODE
  $output | ForEach-Object { Write-Output $_ }
  if ($exitCode -ne 0) { throw "dsl-cicd-sdk-lowering-plan failed with exit code $exitCode" }
  if (-not (($output -join "`n") -match "SdkLoweringEvidencePassedFact")) {
    throw "self-host proof did not reach SdkLoweringEvidencePassedFact"
  }

  Write-Output "self-host check passed"
}
finally {
  Pop-Location
  $workDir = Join-Path $root '.stack-work-codex'
  if ((Test-Path -LiteralPath $workDir) -and -not $env:DSL_CICD_KEEP_WORKDIR) {
    Remove-Item -Recurse -Force -LiteralPath $workDir
  }
}
