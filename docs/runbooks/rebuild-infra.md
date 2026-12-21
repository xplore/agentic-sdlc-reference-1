# Runbook: rebuild the infrastructure

Everything outside the code is in Terraform, so rebuilding is an apply.

| Situation | Action |
|---|---|
| Render's free Postgres expired (30 days) | Run *Actions, IaC* (or merge any `infra/` PR). Terraform recreates the database; the next deploy runs Flyway on the empty schema. Then redeploy the current version to staging and production. |
| A Render service was deleted | Apply; then redeploy the current version (the service starts on the `latest` tag until then) |
| Variables or labels were changed by hand | Apply; Terraform restores the declared values |
| Whole environment from scratch (new accounts) | Follow [../guides/accounts.md](../guides/accounts.md) and run `make bootstrap` |
| State problem in HCP Terraform | Do not delete state. Use `terraform state list` and `terraform import` from a laptop with an approver, then commit any configuration fix through a PR |

After any rebuild: run the smoke test against both URLs (`deploy/smoke-test.sh <url>`) and
check `terraform plan` shows no changes.
