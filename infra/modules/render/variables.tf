variable "region" {
  type = string
}

variable "environments" {
  description = "One web service per environment."
  type        = list(string)
}

variable "image_url" {
  description = "Container image repository (tags/digests are set by the deploy workflow)."
  type        = string
}

variable "registry_user" {
  type = string
}

variable "registry_token" {
  type      = string
  sensitive = true
}

variable "sentry_dsn" {
  type    = string
  default = ""
}
