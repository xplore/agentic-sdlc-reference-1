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
    true (this repo is public): enables the main ruleset, environment reviewers and Pages.
    Set false only for a private copy on GitHub Free, where those are unavailable and the
    compensating controls in docs/guides/governance.md apply. Change visibility only here.
  EOT
  type        = bool
  default     = true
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

variable "gate_mode" {
  description = "Who decides at the three gates: human (people), shadow (people decide, the gatekeeper app records what it would do) or agent (the gatekeeper app decides). See docs/proposal/gate-mode-flag-analysis.md."
  type        = string
  default     = "human"
  validation {
    condition     = contains(["human", "shadow", "agent"], var.gate_mode)
    error_message = "gate_mode must be human, shadow or agent."
  }
}

variable "require_environment_approval" {
  description = "true: production deploys and infrastructure applies wait for a reviewer in GitHub. false: they start without one, but still only when a prod_approvers member triggers them."
  type        = bool
  default     = true
}

variable "gate_mode_overrides" {
  description = "Optional per-gate overrides of gate_mode, keyed by gate (spec, merge, deploy). Leave a gate out to use gate_mode."
  type        = map(string)
  default     = {}
  validation {
    condition     = alltrue([for g, m in var.gate_mode_overrides : contains(["spec", "merge", "deploy"], g) && contains(["human", "shadow", "agent"], m)])
    error_message = "gate_mode_overrides keys must be spec, merge or deploy, and values human, shadow or agent."
  }
}

variable "gatekeeper_app_id" {
  description = "App ID of the taskflow-gatekeeper GitHub App, the identity that decides at gates in agent mode. Not secret; the private key is the GATEKEEPER_PRIVATE_KEY Actions secret."
  type        = string
  default     = "6378100"
  validation {
    condition     = can(regex("^[0-9]+$", var.gatekeeper_app_id))
    error_message = "gatekeeper_app_id must be numeric."
  }
}

variable "gatekeeper_login" {
  description = "Login of the gatekeeper app as GitHub shows it on a run it starts: <app-slug>[bot]. deploy.yml compares the person or app starting a production deploy with it. Empty means no app may."
  type        = string
  default     = "taskflow-gatekeeper[bot]"
  validation {
    condition     = can(regex("^([a-z0-9-]+\\[bot\\])?$", var.gatekeeper_login))
    error_message = "gatekeeper_login must be empty or look like my-app[bot]."
  }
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
