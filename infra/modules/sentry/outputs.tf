output "dsn" {
  value     = var.enabled ? data.sentry_key.default[0].dsn_public : ""
  sensitive = true
}
