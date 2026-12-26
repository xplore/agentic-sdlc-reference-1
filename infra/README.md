# Infrastructure as code

Terraform manages everything outside the code: GitHub governance, Render hosting, Sentry.

![IaC flow](../docs/architecture/rendered/05-infrastructure-as-code.svg)

| Module | Manages |
|---|---|
| `modules/github` | Repo settings, labels, Actions variables (incl. the `AGENTS_ENABLED` kill switch), environments; branch ruleset and environment reviewers when `repo_is_public = true` |
| `modules/render` | One free Postgres (schema per environment), staging and production web services pulling the signed image from GHCR |
| `modules/sentry` | Sentry project; its DSN is injected into both services |

## First-time setup (once, on your laptop)

1. Create the free accounts: HCP Terraform, Render, Sentry (see docs/guides/accounts.md).
2. In HCP Terraform, create a workspace named `agentic-sdlc-reference-1` and set its
   **Execution Mode to Local**. Terraform then runs in GitHub Actions or on your laptop,
   and HCP Terraform only stores the state.
3. Run `make bootstrap` and follow the prompts. It stores tokens as GitHub secrets,
   then runs the first `terraform apply` after you review the plan. To skip the prompts, put
   the values in `~/.config/agentic-sdlc/bootstrap.env` (template: `bootstrap.env.example`).

## Day-to-day changes

1. Change files under `infra/` on a branch and open a PR.
2. `iac.yml` runs `fmt`, `validate` and `tflint`, then posts the `terraform plan` as a PR comment.
3. A CODEOWNER reviews the plan and merges.
4. On `main`, the apply job runs only if the person who triggered it is in `PROD_APPROVERS`.

## Going public

`repo_is_public` is `true` by default. If you started private with `false`, set it to `true` and apply. That one change makes the repo public and switches on the branch ruleset, the
required status checks, and the environment reviewers (unless `require_environment_approval` is `false`, as here).
Then make the SonarCloud project public as well; it doesn't follow GitHub.

## Free-tier notes

- Render's free Postgres expires after 30 days. A plain apply doesn't recreate it
  while the locked one still exists: follow [rebuild-infra.md](../docs/runbooks/rebuild-infra.md).
- Free web services sleep when idle, so the first request after a pause takes up to a minute.
- The lock file (`.terraform.lock.hcl`) is created on the first `terraform init`. Commit it so
  every run uses the same provider builds.
