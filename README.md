# dsl-cicd

Execution backend and SDK-authored self-hosting proof for DSL release workflows.

The SDK lowering business expression lives in `dsl-bootstrap` as
`Bootstrap.SdkLowering`. This repository provides the auditable handler/backend
used by agents to execute that expression against clean bootstrap commits and SDK
baselines.

Current backend scope:

- validate an SDK lowering manifest;
- materialize a candidate SDK tree from tracked bootstrap sources and SDK-owned templates;
- scan the public SDK surface for forbidden bootstrap proof terms;
- run the SDK gate from the candidate tree;
- write diff and evidence reports;
- run a second lowering round and compare tree hashes for stability.

Self-hosting layer:

- `app/SdkLoweringPlan.hs` is written against the newly lowered `framework-sdk`
  public modules from `../dsl-sdk`;
- `dsl-cicd-sdk-lowering-plan` expresses the lowering CI/CD workflow as SDK DSL
  facts, capabilities, sends, handlers, and an app blueprint;
- `scripts/check-self-host.cmd` builds against `../dsl-sdk`, runs the plan, and
  requires the runtime to reach `SdkLoweringEvidencePassedFact`.

This is the agent-run CI/CD backend plus the first SDK-authored CI/CD program.
It is not a GitHub Actions workflow yet. The PowerShell runner remains the
concrete file-materialization backend; the SDK-authored plan is the semantic
self-hosting proof for the workflow shape.

See `docs/operators/sdk-lowering.md` for the operator runbook and
`docs/self-hosting.md` for the canonical SDK lowering self-hosting agent guide.