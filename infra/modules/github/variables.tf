variable "repository" {
  type = string
}

variable "repo_is_public" {
  type = bool
}

variable "prod_approvers" {
  type = list(string)
}

variable "agents_enabled" {
  type = bool
}

variable "require_environment_approval" {
  type = bool
}

variable "gate_mode" {
  type = string
}

variable "gate_mode_overrides" {
  type = map(string)
}

variable "gatekeeper_app_id" {
  type = string
}

variable "gatekeeper_login" {
  type = string
}

variable "deploy_variables" {
  description = "Extra repository variables (deploy targets) for workflows."
  type        = map(string)
}

variable "required_checks" {
  description = "Status checks that must pass before merging (enforced when the repo is public)."
  type        = list(string)
  default = [
    "Build & test (./mvnw verify)",
    "End-to-end (Playwright for Java)",
    "Guardrail hook tests",
    "Secrets (Gitleaks)",
    "SAST (Semgrep)",
    "Dependency CVEs (OSV-Scanner)",
    "Filesystem & IaC (Trivy)",
    "Conventional PR title",
  ]
}
