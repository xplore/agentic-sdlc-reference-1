output "dsn" {
  value     = var.enabled ? data.sentry_key.default[0].dsn["public"] : ""
  sensitive = true
}
