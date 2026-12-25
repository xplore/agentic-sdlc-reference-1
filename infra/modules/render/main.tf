# Hosting on Render's free tier.
#
# Free-tier compromise: Render allows one free Postgres instance, so staging and production
# share it, each with its own schema (DB_SCHEMA). On a paid plan, give each environment its
# own instance by moving render_postgres into the for_each below.

resource "render_registry_credential" "ghcr" {
  name       = "ghcr-taskflow"
  registry   = "GITHUB"
  username   = var.registry_user
  auth_token = var.registry_token
}

resource "render_postgres" "db" {
  name          = "taskflow-db"
  plan          = "free"
  region        = var.region
  version       = "16"
  database_name = "taskflow"
  database_user = "taskflow"
}

locals {
  # internal_connection_string: postgresql://user:password@host/dbname
  # Take host, database and user from the string Render reports, not from the requested
  # database_name/database_user: Render may create the database under a different name.
  db_conn  = render_postgres.db.connection_info.internal_connection_string
  db_host  = regex("@([^/:]+)", local.db_conn)[0]
  db_name  = regex("/([^/?]+)(?:\\?.*)?$", local.db_conn)[0]
  db_user  = regex("^postgres(?:ql)?://([^:@]+)", local.db_conn)[0]
  jdbc_url = "jdbc:postgresql://${local.db_host}:5432/${local.db_name}"
}

# App configuration per environment. Kept outside the service so a hash of it can force a
# replacement (see terraform_data.app_config below).
locals {
  app_env = { for env in var.environments : env => merge(
    {
      DATABASE_URL       = { value = local.jdbc_url }
      DATABASE_USERNAME  = { value = local.db_user }
      DATABASE_PASSWORD  = { value = render_postgres.db.connection_info.password }
      DB_SCHEMA          = { value = env }
      SENTRY_ENVIRONMENT = { value = env }
      # JSON logs (Elastic Common Schema) so Render's log stream is machine-readable
      LOGGING_STRUCTURED_FORMAT_CONSOLE = { value = "ecs" }
      # Render's proxy is the only way in, so the rate limiter keys on the address it appends
      # (the rightmost X-Forwarded-For entry; spec 006). Without it all clients share one limit.
      TASKFLOW_TRUST_PROXY = { value = "true" }
    },
    var.sentry_dsn == "" ? {} : { SENTRY_DSN = { value = var.sentry_dsn } },
    # Optional OpenTelemetry export (for example Grafana Cloud's OTLP gateway)
    var.otlp_endpoint == "" ? {} : {
      # The agent loads many extra classes: the image's own metaspace cap is too small with it
      # (measured for #122), and running out ends the process.
      JDK_JAVA_OPTIONS            = { value = "-javaagent:/otel/opentelemetry-javaagent.jar -XX:MaxMetaspaceSize=192m" }
      OTEL_EXPORTER_OTLP_ENDPOINT = { value = var.otlp_endpoint }
      OTEL_EXPORTER_OTLP_PROTOCOL = { value = "http/protobuf" }
      OTEL_EXPORTER_OTLP_HEADERS  = { value = var.otlp_headers }
      OTEL_RESOURCE_ATTRIBUTES    = { value = "deployment.environment.name=${env}" }
      OTEL_LOGS_EXPORTER          = { value = "none" }
    },
  ) }
}

# Render rejects every in-place update of a free-tier web service: the provider always sends
# maintenance_mode, which Render allows only on paid plans ("maintenance mode can only be
# configured for non-free tier services"). Creating a service works, so a configuration change
# replaces the service instead of updating it. Terraform then writes the new service id and URL
# to the Actions variables, and the deploy workflow follows them. On a paid plan, remove this.
resource "terraform_data" "app_config" {
  for_each = toset(var.environments)
  input    = sha256(jsonencode(local.app_env[each.key]))
}

resource "render_web_service" "app" {
  for_each = toset(var.environments)

  name              = "taskflow-${each.key}"
  plan              = "free"
  region            = var.region
  health_check_path = "/actuator/health/readiness"

  runtime_source = {
    image = {
      image_url              = var.image_url
      tag                    = "latest"
      registry_credential_id = render_registry_credential.ghcr.id
    }
  }

  env_vars = local.app_env[each.key]

  lifecycle {
    # The deploy workflow moves services to a specific signed image digest.
    # Terraform owns the service definition, not which release is running.
    ignore_changes = [runtime_source.image.tag, runtime_source.image.digest]
    # Free tier: replace instead of update (see terraform_data.app_config).
    replace_triggered_by = [terraform_data.app_config[each.key]]
  }
}
