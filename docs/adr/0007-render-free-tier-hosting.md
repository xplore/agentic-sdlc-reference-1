# ADR 0007: Render free tier for staging and production

Status: Accepted

## Context

The demo needs two public environments at no cost, running a container image from a private
registry, with an API for deploys and a Terraform provider.

## Decision

Render free web services for staging and production, pulling the image from GHCR with a
read-only registry credential, and one free Render Postgres shared by both through separate
schemas (`DB_SCHEMA`). Deploys go through the Render API by image digest.

## Consequences

- Positive: zero cost, real HTTPS URLs, API and Terraform support.
- Negative: services sleep when idle (up to a minute to wake, 3 minutes before #126), the free database expires after
  30 days, and staging and production share a database instance. Acceptable for a demo; on a
  paid plan, give each environment its own database (the module notes where).
- Negative: free web services can't be updated in place through the Render provider (it always
  sends paid-only maintenance-mode settings), so a configuration change replaces the service.
  Terraform publishes the new service id and URL to the pipelines; see the IaC guide.

## Alternatives considered

- Fly.io, Railway, Koyeb: free tiers changed or need a card; weaker Terraform support.
- A cloud provider (AWS, GCP, Azure) free tier: more realistic but much more setup and
  risk of surprise costs for a demo.
