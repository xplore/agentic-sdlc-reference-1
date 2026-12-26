# Runbook: deploy

## Staging (automatic)

Merging the release-please PR tags `vX.Y.Z` and runs *Release*: re-verify, build, sign,
SBOM, deploy to staging, smoke test. Check the run summary for the image digest.

## Production (Gate 3)

Prerequisites: you are in `PROD_APPROVERS`; the version deployed to staging successfully.

1. *Actions, Deploy, Run workflow.* Environment `production`, version `vX.Y.Z`.
2. A *preflight* job runs first. It checks the environment
   name, that the version looks like `v1.2.3` (with the `v`), that you are an approver, that
   the release tag exists, that the version passed staging (production only), and that the
   image exists. If it fails, fix the request and run again.
3. The deploy job (which first waits for a reviewer only if `require_environment_approval` is `true`; it is `false` here)
   repeats its checks, in order: you are an approver, the
   version passed staging, the image is signed by this repo's release workflow. Then it
   deploys **by digest** and runs the read-only smoke test.
4. Confirm: the run is green, *Deployments, production* shows the version, and
   `<PRODUCTION_URL>/actuator/info` reports it.

To see what the deploy gate would decide, run *Actions, Gate - deploy* with the version. A dry run (the default)
starts nothing and lists its reasons in the run summary.

From a terminal: `gh workflow run deploy.yml -f environment=production -f version=vX.Y.Z`

## If it fails

| Failed step | Meaning | Action |
|---|---|---|
| Preflight (`Check <version> for <environment>`) | The request is invalid, for example version `0.13.0` instead of `v0.13.0`, no such release tag, or no successful staging deploy | Read the error, fix the input, run Deploy again |
| Gate: production approver | You are not in `PROD_APPROVERS` | Ask an approver; change the list via Terraform |
| Gate: production only after staging | This version never passed staging | Deploy it to staging first |
| Gate: image signed | Signature missing or not from this repo's release workflow | **Stop.** Treat as a security incident ([incident.md](incident.md)) |
| Deploy to Render | Render rejected or failed the deploy | The previous version keeps serving. If it only timed out at `update_in_progress`, retry once. Otherwise, or if it hangs again, read the deploy log in the Render dashboard first |
| Smoke test | New version is unhealthy or wrong. In production the same run then calls `rollback.yml`, which redeploys the last good signed version by digest, smoke-tests it and opens an `incident` issue with the result | Read the incident issue; see [rollback.md](rollback.md) |
