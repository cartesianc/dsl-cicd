# dsl-cicd

Execution backend for DSL release workflows.

The SDK lowering business expression lives in `dsl-bootstrap` as
`Bootstrap.SdkLowering`. This repository provides the auditable handler/backend
used by agents to execute that expression against clean bootstrap commits and SDK
baselines.

Current scope:

- validate an SDK lowering manifest;
- materialize a candidate SDK tree from tracked bootstrap sources and SDK-owned templates;
- scan the public SDK surface for forbidden bootstrap proof terms;
- run the SDK gate from the candidate tree;
- write diff and evidence reports;
- run a second lowering round and compare tree hashes for stability.

This is the agent-run CI/CD backend, not a GitHub Actions workflow yet. The next
step after the manual flow is stable is to wrap these same commands in repository
CI without changing the semantic source of truth.

See `docs/operators/sdk-lowering.md` for the operator runbook.
