locals {
  image_repository = "ghcr.io/${lower(var.github_owner)}/taskflow"
}

# The repository already exists (created by hand). Adopt it instead of recreating it.
import {
  to = module.github.github_repository.this
  id = var.repository
}

# GitHub created these labels when the demo issues were opened. Adopt them as well.
import {
  for_each = toset(["needs-triage", "type:feature", "type:bug"])
  to       = module.github.github_issue_label.this[each.key]
  id       = "${var.repository}:${each.key}"
}

module "sentry" {
  source       = "./modules/sentry"
  enabled      = var.enable_sentry
  organization = var.sentry_organization
  team         = var.sentry_team
}

module "render" {
  source         = "./modules/render"
  region         = var.render_region
  image_url      = local.image_repository
  registry_user  = var.github_owner
  registry_token = var.ghcr_read_token
  sentry_dsn     = module.sentry.dsn
  otlp_endpoint  = var.otlp_endpoint
  otlp_headers   = var.otlp_headers
  environments   = ["staging", "production"]
}

module "github" {
  source         = "./modules/github"
  repository     = var.repository
  repo_is_public = var.repo_is_public
  prod_approvers = var.prod_approvers
  agents_enabled = var.agents_enabled

  gate_mode           = var.gate_mode
  gate_mode_overrides = var.gate_mode_overrides
  gatekeeper_app_id   = var.gatekeeper_app_id
  gatekeeper_login    = var.gatekeeper_login

  require_environment_approval = var.require_environment_approval

  # Deploy targets published to workflows as repository variables
  deploy_variables = {
    RENDER_STAGING_SERVICE_ID    = module.render.service_ids["staging"]
    RENDER_PRODUCTION_SERVICE_ID = module.render.service_ids["production"]
    STAGING_URL                  = module.render.urls["staging"]
    PRODUCTION_URL               = module.render.urls["production"]
    IMAGE_REPOSITORY             = local.image_repository
  }
}
