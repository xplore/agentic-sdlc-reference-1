# Runbook: rebuild the infrastructure

Everything outside the code is in Terraform, so rebuilding is an apply.

| Situation | Action |
|---|---|
| Render's free Postgres expired (30 days) | Render locks the database, then deletes it 14 days later. While it still exists, a normal apply changes nothing, so replace it from a laptop: first `export TF_VAR_require_environment_approval=false` (or the apply turns the approval step back on), then `bash infra/bootstrap.sh -replace='module.render.render_postgres.db'`. Read the plan: the services are replaced too, and get new URLs. Then redeploy the current version to staging and production; Flyway fills the empty database. **The data is lost.** Not practised yet in this repo. |
| A Render service was deleted | Apply; then redeploy the current version (the service starts on the `latest` tag until then) |
| Variables or labels were changed by hand | Apply; Terraform restores the declared values |
| Whole environment from scratch (new accounts) | Follow [../guides/accounts.md](../guides/accounts.md) and run `make bootstrap` |
| State problem in HCP Terraform | Do not delete state. Use `terraform state list` and `terraform import` from a laptop with an approver, then commit any configuration fix through a PR |

After any rebuild: run the smoke test against both URLs (`deploy/smoke-test.sh <url>`) and
check `terraform plan` shows no changes.
