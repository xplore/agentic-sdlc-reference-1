locals {
  image_repository = "ghcr.io/${lower(var.github_owner)}/taskflow"
}

# The repository already exists (created by hand). Adopt it instead of recreating it.
import {
  to = module.github.github_repository.this
  id = var.repository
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

  # Deploy targets published to workflows as repository variables
  deploy_variables = {
    RENDER_STAGING_SERVICE_ID    = module.render.service_ids["staging"]
    RENDER_PRODUCTION_SERVICE_ID = module.render.service_ids["production"]
    STAGING_URL                  = module.render.urls["staging"]
    PRODUCTION_URL               = module.render.urls["production"]
    IMAGE_REPOSITORY             = local.image_repository
  }
}
