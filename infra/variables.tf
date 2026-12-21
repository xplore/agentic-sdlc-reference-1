variable "github_owner" {
  description = "GitHub user or organization that owns the repository."
  type        = string
}

variable "repository" {
  description = "Repository name."
  type        = string
  default     = "agentic-sdlc-reference-1"
}

variable "repo_is_public" {
  description = <<-EOT
    false while the repo is private on GitHub Free: branch rulesets, environment reviewers and
    Pages are unavailable, so compensating controls are used instead (see docs/governance).
    Set to true when the repo goes public to switch on the real platform protections.
  EOT
  type        = bool
  default     = false
}

variable "prod_approvers" {
  description = "GitHub usernames allowed to approve production deploys and infrastructure applies."
  type        = list(string)
}

variable "agents_enabled" {
  description = "Global kill switch for every agent workflow. false stops all agents immediately."
  type        = bool
  default     = true
}

variable "render_region" {
  description = "Render region for all services."
  type        = string
  default     = "oregon"
}

variable "ghcr_read_token" {
  description = "GitHub token with read:packages, used by Render to pull the private image from GHCR."
  type        = string
  sensitive   = true
}

variable "enable_sentry" {
  description = "Create a Sentry project and wire its DSN into the services."
  type        = bool
  default     = true
}

variable "sentry_organization" {
  description = "Sentry organization slug (required when enable_sentry is true)."
  type        = string
  default     = ""
}

variable "sentry_team" {
  description = "Sentry team slug that owns the project."
  type        = string
  default     = ""
}

variable "otlp_endpoint" {
  description = "Optional OTLP endpoint (e.g. Grafana Cloud). Empty keeps the OpenTelemetry agent off."
  type        = string
  default     = ""
}

variable "otlp_headers" {
  description = "Optional OTLP auth headers. Set via TF_VAR_otlp_headers, never in a file."
  type        = string
  default     = ""
  sensitive   = true
}

variable "sentry_base_url" {
  description = "Sentry API URL for the organization's region: https://sentry.io/api/ (US) or https://de.sentry.io/api/ (EU)."
  type        = string
  default     = "https://sentry.io/api/"
}
