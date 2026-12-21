# Runbook: deploy

## Staging (automatic)

Merging the release-please PR tags `vX.Y.Z` and runs *Release*: re-verify, build, sign,
SBOM, deploy to staging, smoke test. Check the run summary for the image digest.

## Production (Gate 3)

Prerequisites: you are in `PROD_APPROVERS`; the version deployed to staging successfully.

1. *Actions, Deploy, Run workflow.* Environment `production`, version `vX.Y.Z`.
2. The workflow checks, in order: you are an approver, the version passed staging, the image
   is signed by this repo's release workflow. Then it deploys **by digest** and runs the
   read-only smoke test.
3. Confirm: the run is green, *Deployments, production* shows the version, and
   `<PRODUCTION_URL>/actuator/info` reports it.

From a terminal: `gh workflow run deploy.yml -f environment=production -f version=vX.Y.Z`

## If it fails

| Failed step | Meaning | Action |
|---|---|---|
| Gate: production approver | You are not in `PROD_APPROVERS` | Ask an approver; change the list via Terraform |
| Gate: production only after staging | This version never passed staging | Deploy it to staging first |
| Gate: image signed | Signature missing or not from this repo's release workflow | **Stop.** Treat as a security incident ([incident.md](incident.md)) |
| Deploy to Render | Render rejected or failed the deploy | Check the Render dashboard events; the previous version keeps serving |
| Smoke test | New version is unhealthy or wrong | [rollback.md](rollback.md) |
