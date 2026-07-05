# SDK-Lowered CI/CD Self-Hosting Proof

## Answer

The first backend version was not self-hosted in the strong sense: it was a
PowerShell handler/backend plus manifest schemas. The SDK lowering business was
expressed in bootstrap, and the runner produced a stable lowered SDK, but the
`dsl-cicd` program itself was not authored with that newly lowered SDK.

This repository now contains the first self-hosting layer:

- `dsl-cicd-sdk-lowering-plan` is a Haskell executable written against the newly
  lowered `framework-sdk` public modules.
- `stack.yaml` includes `../dsl-sdk`, so the local build compiles the current
  lowered SDK before compiling `dsl-cicd`.
- The executable expresses the SDK lowering CI/CD workflow as SDK DSL facts,
  capabilities, sends, handlers, and an app blueprint.
- The PowerShell runner remains a handler/backend implementation. It is not the
  semantic source of the workflow.

## Public SDK Modules Used

The self-hosted plan imports only the SDK frontend surface:

```text
Framework.App
Framework.Ast
Framework.Business
Framework.Handler
```

It does not import bootstrap internals or SDK internal modules.

## Check

Run:

```powershell
.\scripts\check-self-host.cmd
```

The check builds `dsl-cicd` against `../dsl-sdk`, runs
`dsl-cicd-sdk-lowering-plan`, and requires the runtime trace to reach:

```text
SdkLoweringEvidencePassedFact
```

## Proof Boundary

This is a v1 self-hosting proof of the CI/CD business program. The concrete file
materialization remains implemented by `scripts/sdk-lowering.ps1` as a handler
backend. The next stronger proof is to replace the placeholder Haskell handlers
with handlers that call the same backend operations and compare their reports
against the existing round-1/round-2 evidence.
