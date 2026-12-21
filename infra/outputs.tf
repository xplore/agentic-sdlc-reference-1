output "staging_url" {
  value = module.render.urls["staging"]
}

output "production_url" {
  value = module.render.urls["production"]
}

output "governance_mode" {
  description = "Which set of merge/deploy protections is active."
  value       = var.repo_is_public ? "platform-enforced (public repo)" : "compensating controls (private repo on GitHub Free)"
}
