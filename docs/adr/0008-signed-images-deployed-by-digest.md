# ADR 0008: Signed images, deployed by digest

Status: Accepted

## Context

If agents write code, the path from merge to production must prove that what runs is exactly
what passed the gates, built by our pipeline, with a known bill of materials.

## Decision

Only `release.yml`, on a release tag, builds the image. It re-runs `./mvnw verify` on the
tagged commit, pushes to GHCR with build provenance, signs the digest with keyless cosign
(Sigstore OIDC), and attests and attaches an SPDX SBOM. `deploy.yml` verifies the signature
against this repository's release workflow identity and deploys **by digest**. Production
also requires an approver and a successful staging deploy of the same commit.

## Consequences

- Positive: tags cannot be swapped under us; a tampered or foreign image cannot deploy;
  rollback is redeploying an older signed digest.
- Positive: SBOMs make vulnerability response a lookup.
- Negative: hotfixes still go through a release (by design).

## Alternatives considered

- Deploy by tag: simpler but mutable.
- Key-based signing: requires managing a private key; keyless avoids long-lived secrets.
