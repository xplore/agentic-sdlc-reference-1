terraform {
  required_version = ">= 1.10"

  # State lives in HCP Terraform (free tier). Organization and workspace come from the
  # TF_CLOUD_ORGANIZATION and TF_WORKSPACE environment variables (see infra/README.md).
  # The workspace uses "local" execution, so plans run in GitHub Actions or on your laptop.
  cloud {}

  required_providers {
    github = {
      source  = "integrations/github"
      version = "~> 6.13"
    }
    render = {
      source  = "render-oss/render"
      version = "~> 1.9"
    }
    sentry = {
      source  = "jianyuan/sentry"
      version = "~> 0.19"
    }
  }
}

# Credentials come from environment variables, never from files in this repo:
#   GITHUB_TOKEN       fine-grained PAT: Administration, Environments, Variables (read/write) on this repo
#   RENDER_API_KEY     Render account API key
#   RENDER_OWNER_ID    Render workspace id (usr-... or tea-...)
#   SENTRY_AUTH_TOKEN  Sentry auth token (project:admin, org:read)
provider "github" {
  owner = var.github_owner
}

provider "render" {}

provider "sentry" {
  # EU-hosted organizations must use their region's API (https://de.sentry.io/api/).
  base_url = var.sentry_base_url
}
