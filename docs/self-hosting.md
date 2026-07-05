# SDK Lowering Self-Hosting Agent Guide

This is the canonical `dsl-cicd` document for the SDK lowering self-bootstrap
workflow. SDK repository documents may link here for provenance, but the CI/CD
workflow shape and self-hosting boundary are owned here.

## Current Answer

The first `dsl-cicd` backend version was not self-hosted in the strong sense: it
was a PowerShell handler/backend plus manifest schemas. The SDK lowering
business was expressed in bootstrap, and the runner produced a stable lowered
SDK, but the `dsl-cicd` program itself was not authored with that newly lowered
SDK.

`dsl-cicd` now contains the first self-hosting layer:

- `app/SdkLoweringPlan.hs` is a Haskell executable written against the newly
  lowered `framework-sdk` public modules from `../dsl-sdk`.
- `stack.yaml` includes `../dsl-sdk`, so the local build compiles the current
  lowered SDK before compiling `dsl-cicd`.
- `dsl-cicd-sdk-lowering-plan` expresses the SDK lowering CI/CD workflow as SDK
  DSL facts, capabilities, sends, handlers, and an app blueprint.
- `scripts/sdk-lowering.ps1` remains the concrete handler/backend for file
  materialization, reports, gates, and stability comparison.

## Bootstrap Sequence

The self-bootstrap loop is intentionally staged rather than hidden inside one
opaque CI workflow.

### Phase 0: Seed Baseline

Freeze the current `dsl-sdk` as the seed SDK baseline.

Required evidence:

- SDK commit.
- Bootstrap source commit.
- `scripts/check-sdk.cmd` result.
- Seed public surface.
- Forbidden-surface scan result.

The seed is a reference artifact and initial public shape. It is not treated as
proof that SDK releases are already generated from bootstrap semantics.

### Phase 1: Bootstrap Business Expression

Express SDK lowering in bootstrap DSL first. The bootstrap expression owns the
facts, artifacts, capabilities, and workflow semantics.

The business must cover:

- resolving a bootstrap commit;
- validating the bootstrap gate;
- selecting the SDK public surface;
- validating the lowering manifest;
- generating an SDK candidate tree;
- writing provenance;
- scanning forbidden public surface;
- running the SDK gate;
- publishing candidate reports;
- comparing a second lowering round.

GitHub Actions are intentionally out of scope at this stage. Agents run the flow
manually until the semantics are stable.

### Phase 2: Lower SDK Candidate

Generate the SDK candidate from controlled bootstrap sources and lowering rules.
The candidate must not depend on a dirty bootstrap worktree or an untracked
`framework-sdk/` directory.

The candidate must preserve the six SDK frontend entry modules:

```text
Framework.App
Framework.Ast
Framework.Business
Framework.Handler
Framework.Diagnosis
Framework.Visualization
```

The candidate must not expose bootstrap proof/internal surfaces such as
TrustBase, FixedPoint, SelfArtifact, Evidence, Witness, or
Architecture.Concern.

### Phase 3: Replace Seed SDK

Replace the seed SDK only after the candidate has a passing SDK gate and complete
reports:

- diff report;
- provenance update;
- public API change summary;
- forbidden-surface result;
- SDK gate log.

If the SDK gate fails, fix the bootstrap semantic expression, lowering manifest,
or SDK gate. Do not hand-patch the SDK candidate first.

### Phase 4: Second Lowering Round

Run the same lowering flow again after the candidate has replaced the seed SDK.
The second candidate should be stable against the first replacement, or all drift
must be explainable by metadata/provenance changes.

### Phase 5: SDK-Authored CI/CD Program

Use the newly lowered SDK to author the CI/CD workflow program itself.

In this repository that program is:

```text
app/SdkLoweringPlan.hs
```

It imports only SDK frontend modules:

```text
Framework.App
Framework.Ast
Framework.Business
Framework.Handler
```

This proves that the CI/CD workflow shape can be represented from the newly
lowered SDK public DSL rather than from the old seed SDK or from external shell
logic.

## Commands

Run the concrete backend flow from the operator runbook:

```powershell
.\scripts\sdk-lowering.cmd validate-manifest ...
.\scripts\sdk-lowering.cmd lower ... -RunSdkGate
.\scripts\sdk-lowering.cmd lower ... -RunSdkGate -StableAgainst ...
```

Run the SDK-authored self-hosting check:

```powershell
.\scripts\check-self-host.cmd
```

The self-hosting check builds `dsl-cicd` against `../dsl-sdk`, runs
`dsl-cicd-sdk-lowering-plan`, and requires the runtime trace to reach:

```text
SdkLoweringEvidencePassedFact
```

## Agent Rules

- Do not make a GitHub Actions workflow the semantic source of lowering rules.
- Keep semantics in bootstrap DSL and the SDK-authored workflow plan.
- Treat shell scripts as handlers/backends, not as the business definition.
- Do not read `.git`, `.stack-work-codex`, build caches, untracked worktrees, or
  untracked `framework-sdk/` as lowering inputs.
- Do not add arbitrary command/script/eval fields to the lowering manifest.
- If a candidate fails, classify the fault as missing bootstrap semantics,
  missing lowering rules, missing SDK gate coverage, or intentional SDK-owned
  drift.
- Record provenance for every round: bootstrap commit, lowering rule version,
  SDK gate result, diff summary, and stability result.

## Proof Boundary

This is a v1 self-hosting proof of the CI/CD business program. It proves that the
workflow shape is authored with the newly lowered SDK public DSL.

It does not yet prove that every concrete backend operation is implemented as a
real Haskell handler. The current concrete file materialization remains in
`scripts/sdk-lowering.ps1`.

The next stronger proof is to replace the placeholder handlers in
`app/SdkLoweringPlan.hs` with real handlers that invoke the backend operations
and compare their reports against the existing round-1/round-2 evidence.

## Acceptance Criteria

- The seed SDK baseline is clearly recorded.
- Bootstrap contains the auditable SDK lowering business expression.
- Round 1 lowered SDK can replace the seed SDK and pass the SDK gate.
- Round 2 lowering reuses the same rules and is stable or explainably different.
- `dsl-cicd` contains a CI/CD workflow program written with the newly lowered
  SDK public DSL.
- `scripts/check-self-host.cmd` passes and reaches
  `SdkLoweringEvidencePassedFact`.