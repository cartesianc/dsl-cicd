# SDK Lowering Operator Runbook

## Role

`dsl-cicd` executes the SDK lowering workflow declared in bootstrap. It must not
invent semantic rules that are absent from the bootstrap business expression or
the reviewed manifest.

The canonical self-hosting agent guide is `docs/self-hosting.md`.

The repository now has two cooperating layers:

- `scripts/sdk-lowering.ps1` is the concrete handler/backend that validates,
  materializes, gates, and records candidate SDK trees.
- `app/SdkLoweringPlan.hs` is the SDK-authored CI/CD workflow program compiled
  against the newly lowered `../dsl-sdk` public surface.

## Required Inputs

- `dsl-bootstrap` repository containing the reviewed bootstrap commit.
- `dsl-sdk` repository containing the seed or current SDK baseline.
- `sdk-lowering-manifest.v1.json` that declares tracked bootstrap sources,
  SDK-owned retained files, exact public modules, rewrite rules, and evidence
  requirements.

## Manual CI/CD Flow

1. Validate the manifest.

   ```powershell
   .\scripts\sdk-lowering.cmd validate-manifest `
     -Manifest D:\haskell\sdk-release\dsl-sdk\provenance\sdk-lowering-seed-2026-07-06\sdk-lowering-manifest.seed.v1.json `
     -BootstrapRepo D:\haskell\sdk-release\dsl-bootstrap `
     -SdkRepo D:\haskell\sdk-release\dsl-sdk
   ```

2. Generate round 1 from the seed SDK and run the SDK gate.

   ```powershell
   .\scripts\sdk-lowering.cmd lower `
     -Manifest D:\haskell\sdk-release\dsl-sdk\provenance\sdk-lowering-seed-2026-07-06\sdk-lowering-manifest.seed.v1.json `
     -BootstrapRepo D:\haskell\sdk-release\dsl-bootstrap `
     -SdkRepo D:\haskell\sdk-release\dsl-sdk `
     -OutDir D:\haskell\sdk-release\dsl-sdk\provenance\sdk-lowering-round-1 `
     -RunSdkGate
   ```

3. Generate round 2 from the round 1 candidate and compare stability.

   ```powershell
   .\scripts\sdk-lowering.cmd lower `
     -Manifest D:\haskell\sdk-release\dsl-sdk\provenance\sdk-lowering-seed-2026-07-06\sdk-lowering-manifest.seed.v1.json `
     -BootstrapRepo D:\haskell\sdk-release\dsl-bootstrap `
     -SdkRepo D:\haskell\sdk-release\dsl-sdk\provenance\sdk-lowering-round-1\candidate `
     -OutDir D:\haskell\sdk-release\dsl-sdk\provenance\sdk-lowering-round-2 `
     -RunSdkGate `
     -StableAgainst D:\haskell\sdk-release\dsl-sdk\provenance\sdk-lowering-round-1\candidate
   ```

4. Replace the SDK only after round 2 evidence is `passed`.

5. Run `scripts\check-sdk.cmd` in the replaced SDK root and save the log beside
   the lowering reports.

6. Run the SDK-authored self-hosting proof.

   ```powershell
   .\scripts\check-self-host.cmd
   ```

   This builds `dsl-cicd` against `../dsl-sdk`, runs
   `dsl-cicd-sdk-lowering-plan`, and requires `SdkLoweringEvidencePassedFact`.
   It proves the CI/CD workflow program can be expressed by the newly lowered SDK
   public DSL. It does not replace the concrete materialization backend yet.

## Guardrails

- Read bootstrap files only through `git show <commit>:<path>` from the manifest
  allowlist.
- Do not read untracked `framework-sdk/`, `.git`, `.stack-work-codex`, `dist`,
  `dist-newstyle`, `.codex`, or `.agents` directories as lowering input.
- Keep the exact public SDK modules: `Framework.App`, `Framework.Ast`,
  `Framework.Business`, `Framework.Handler`, `Framework.Diagnosis`, and
  `Framework.Visualization`.
- Do not expose TrustBase, FixedPoint, SelfArtifact, Evidence, Witness, or
  Architecture.Concern through the public SDK surface.
- If the SDK gate fails, fix bootstrap semantics, the manifest/lowering rules, or
  the SDK gate. Do not patch holes directly in the SDK candidate.