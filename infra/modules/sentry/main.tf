# Error tracking. Sentry's default alert rules email the team on new issues; the Ops agent
# reads Sentry issues when asked to investigate.
resource "sentry_project" "taskflow" {
  count         = var.enabled ? 1 : 0
  organization  = var.organization
  teams         = [var.team]
  name          = "taskflow"
  slug          = "taskflow"
  platform      = "java-spring-boot"
  default_rules = true
  default_key   = true
}

data "sentry_key" "default" {
  count        = var.enabled ? 1 : 0
  organization = var.organization
  project      = sentry_project.taskflow[0].slug
  first        = true
}
