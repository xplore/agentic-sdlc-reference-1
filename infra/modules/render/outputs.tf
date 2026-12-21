output "service_ids" {
  value = { for env, svc in render_web_service.app : env => svc.id }
}

output "urls" {
  value = { for env, svc in render_web_service.app : env => svc.url }
}
