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
  and the gatekeeper app are not on that list. `deploy.yml` and `iac.yml` check the account that
  triggered the run against it, and Terraform manages the list;
- production accepts only a signed release that already passed staging;
- a smoke test runs after every deploy;
- merging to `main` still requires a pull request with every required check green.

## Consequences

Positive:

- Releases reach production without waiting for someone to be available.
- One maintainer no longer approves their own request, which added a click but no second opinion.

Negative:

- Nobody takes a second look before a release goes live.
- Anything holding a `PROD_APPROVERS` member's credentials can deploy. That includes the owner's
  own assistant sessions, so those credentials matter more than before.
- Merging a change under `infra/` applies it straight away. The plan on the pull request is the
  last chance to catch a mistake.

The owner holds this decision. Revisit it when a second maintainer joins, because an approval
would then be a real second opinion. To undo it, remove `TF_VAR_require_environment_approval`
from `iac.yml` and apply.

## Alternatives considered

- **Keep the approval step.** Rejected by the owner: every release waited for one person.
- **Let the gatekeeper app approve deploys** (agent mode for the production gate, #78). Built
  since, but switched off and never used live. It would add an independent check and could replace this decision later.
- **Remove the reviewers by hand in GitHub settings.** Rejected: Terraform would put them back,
  and the change would not be recorded.
