# Repository governance as code: settings, labels, workflow variables, environments and,
# when the repo is public, the platform-enforced merge and deploy protections.

# Trivy GIT-0003 only recognises the deprecated `vulnerability_alerts` argument. Alerts are
# enabled by the github_repository_vulnerability_alerts resource below, which replaces it.
# GIT-0001 flags every public repository. This one is public on purpose: it is a reference
# project, and only public repos on GitHub Free get rulesets and environment reviewers.
#trivy:ignore:GIT-0003
#trivy:ignore:GIT-0001
resource "github_repository" "this" {
  name        = var.repository
  description = "Reference platform for an AI-agent-driven SDLC: Claude Code agents, quality gates, IaC, human approval gates."
  visibility  = var.repo_is_public ? "public" : "private"
  topics      = ["agentic-ai", "sdlc", "claude-code", "spring-boot", "react", "terraform", "devops"]

  has_issues   = true
  has_projects = true
  has_wiki     = false

  # Squash-only, linear history; branch cleaned up after merge
  allow_merge_commit          = false
  allow_rebase_merge          = false
  allow_squash_merge          = true
  squash_merge_commit_title   = "PR_TITLE"
  squash_merge_commit_message = "PR_BODY"
  delete_branch_on_merge      = true
  allow_auto_merge            = false


  dynamic "pages" {
    for_each = var.repo_is_public ? [1] : []
    content {
      build_type = "workflow"
    }
  }

  lifecycle {
    prevent_destroy = true
  }
}

# Workflows get a read-only token unless they ask for more, and can never approve a PR
# (an Actions approval would otherwise count toward the required review once public).
resource "github_workflow_repository_permissions" "this" {
  repository                       = github_repository.this.name
  default_workflow_permissions     = "read"
  can_approve_pull_request_reviews = false
}

resource "github_repository_vulnerability_alerts" "this" {
  repository = github_repository.this.name
  enabled    = true
}

locals {
  # The gates at which the gatekeeper app merges pull requests: spec PRs (gate 1), code PRs (gate 2)
  gatekeeper_merges = anytrue([
    for gate in ["spec", "merge"] : lookup(var.gate_mode_overrides, gate, var.gate_mode) == "agent"
  ])

  labels = {
    "agent:spec"      = { color = "7C3AED", description = "Ask the Spec agent to write a spec for this issue" }
    "agent:implement" = { color = "7C3AED", description = "Ask the Implementer agent to build an approved spec" }
    "agent-authored"  = { color = "C4B5FD", description = "Pull request written by an agent" }
    "needs-triage"    = { color = "FBBF24", description = "Not yet triaged" }
    "needs-human"     = { color = "D97706", description = "An agent stopped and handed off to a person" }
    "gate:auto"       = { color = "0EA5E9", description = "Merged by the gatekeeper app in agent mode (counts toward the daily cap)" }
    "incident"        = { color = "B91C1C", description = "A production deploy failed and was rolled back, or needs to be" }
    "autonomy-paused" = { color = "B91C1C", description = "Circuit breaker: while an issue with this label is open, every gate is human" }
    "security"        = { color = "DB2777", description = "Needs security review" }
    "governance"      = { color = "475569", description = "Guardrail or process issue" }
    "type:feature"    = { color = "16A34A", description = "New capability" }
    "type:bug"        = { color = "DC2626", description = "Something is broken" }
    "size:S"          = { color = "E2E8F0", description = "Small change" }
    "size:M"          = { color = "CBD5E1", description = "Medium change" }
    "size:L"          = { color = "94A3B8", description = "Large change: consider splitting" }
  }

  # Per-gate overrides become GATE_MODE_<GATE>; a gate without one simply has no variable,
  # which .github/actions/gate-mode reads as "use GATE_MODE".
  gate_mode_overrides = { for g, m in var.gate_mode_overrides : "GATE_MODE_${upper(g)}" => m }

  variables = merge(var.deploy_variables, local.gate_mode_overrides, {
    AGENTS_ENABLED     = tostring(var.agents_enabled)
    PROD_APPROVERS     = join(",", var.prod_approvers)
    GUARD_MAIN_ENABLED = tostring(!var.repo_is_public)
    IAC_ENABLED        = "true"
    GATE_MODE          = var.gate_mode
    GATEKEEPER_APP_ID  = var.gatekeeper_app_id
    GATEKEEPER_LOGIN   = var.gatekeeper_login
  })
}

resource "github_issue_label" "this" {
  for_each    = local.labels
  repository  = github_repository.this.name
  name        = each.key
  color       = each.value.color
  description = each.value.description
}

resource "github_actions_variable" "this" {
  for_each      = local.variables
  repository    = github_repository.this.name
  variable_name = each.key
  value         = each.value
}

data "github_user" "approver" {
  for_each = toset(var.prod_approvers)
  username = each.value
}

resource "github_repository_environment" "staging" {
  repository  = github_repository.this.name
  environment = "staging"
}

# Production requires a human approval. On a private GitHub Free repo, environment reviewers
# are unavailable, so deploy.yml enforces PROD_APPROVERS itself (compensating control).
# require_environment_approval = false removes the approval click here and on infrastructure;
# only a PROD_APPROVERS member can still start either one, which no agent is.
resource "github_repository_environment" "production" {
  repository          = github_repository.this.name
  environment         = "production"
  prevent_self_review = false

  dynamic "reviewers" {
    for_each = var.repo_is_public && var.require_environment_approval ? [1] : []
    content {
      users = [for u in data.github_user.approver : u.id]
    }
  }
}

# Infrastructure applies follow the same approval rule as production deploys.
resource "github_repository_environment" "infrastructure" {
  repository  = github_repository.this.name
  environment = "infrastructure"

  dynamic "reviewers" {
    for_each = var.repo_is_public && var.require_environment_approval ? [1] : []
    content {
      users = [for u in data.github_user.approver : u.id]
    }
  }
}

# Platform-enforced merge protection. Only available for public repos on GitHub Free.
resource "github_repository_ruleset" "main" {
  count       = var.repo_is_public ? 1 : 0
  name        = "protect-main"
  repository  = github_repository.this.name
  target      = "branch"
  enforcement = "active"

  # One human maintainer: GitHub never counts an author's own approval, so without this their
  # own PRs (release PRs included, which use their token) could never merge. Admins may bypass
  # the rules only by merging a PR, never by pushing to main. Agents are not admins, so their
  # PRs still need the code owner's review and every required check.
  bypass_actors {
    actor_id    = 5 # built-in repository role: admin (role IDs: GitHub REST docs, "rulesets")
    actor_type  = "RepositoryRole"
    bypass_mode = "pull_request"
  }

  # Spec 020 AC12 and spec 017: only while the spec or merge gate mode is agent, the gatekeeper app may merge
  # a pull request without a code-owner review (it cannot give one). Pull requests only, never a
  # push. Its act job merges only after the policy saw every required check pass and the head SHA
  # it approved. With both in human or shadow mode this block does not exist.
  dynamic "bypass_actors" {
    for_each = local.gatekeeper_merges ? [var.gatekeeper_app_id] : []
    content {
      actor_id    = tonumber(bypass_actors.value)
      actor_type  = "Integration"
      bypass_mode = "pull_request"
    }
  }

  conditions {
    ref_name {
      include = ["~DEFAULT_BRANCH"]
      exclude = []
    }
  }

  rules {
    deletion                = true
    non_fast_forward        = true
    required_linear_history = true

    pull_request {
      required_approving_review_count   = 1
      require_code_owner_review         = true
      dismiss_stale_reviews_on_push     = true
      require_last_push_approval        = true
      required_review_thread_resolution = true
    }

    required_status_checks {
      strict_required_status_checks_policy = true
      dynamic "required_check" {
        for_each = var.required_checks
        content {
          context = required_check.value
        }
      }
    }
  }
}
