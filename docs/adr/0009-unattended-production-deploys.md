# ADR 0009: Production deploys and infrastructure applies run without an approval step

Status: Accepted

## Context

Production deploys and Terraform applies waited for a reviewer in GitHub. With one maintainer,
the person starting a deploy was also the person approving it. On 2026-12-25 the owner decided
to stop approving each one and let them run unattended.

## Decision

`require_environment_approval` is `false` for this repository (set in `iac.yml`). The Terraform
default stays `true`, so anyone reusing this setup keeps the approval step unless they opt out.

These controls remain:

- only a `PROD_APPROVERS` member can start a production deploy or an apply. The workflow agents
  and the gatekeeper app are not on that list;
- production accepts only a signed release that already passed staging;
- a smoke test runs after every deploy;
- merging to `main` still requires a pull request with every required check green.

## Consequences

- Releases reach production faster, with no second look before they do.
- Anything holding a `PROD_APPROVERS` member's credentials can deploy. That includes the owner's
  own assistant sessions, so those credentials matter more than before.
- Merging a change under `infra/` applies it straight away. The plan on the pull request is the
  last chance to catch a mistake.
- To undo it, remove `TF_VAR_require_environment_approval` from `iac.yml` and apply.
