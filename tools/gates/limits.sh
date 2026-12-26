#!/usr/bin/env bash
# Shared gate limits. Source this file; never hard-code these values elsewhere.
# shellcheck disable=SC2034  # read by the scripts that source this file
# Autonomous merges allowed per day (spec 020).
DAILY_MERGE_CAP=5
# Production deploys the gatekeeper may start per 24 hours (spec 024 AC3.6).
DAILY_DEPLOY_CAP=2
# Required check names ('|'-separated); same default as gather-facts.sh (spec 024 AC3.3).
# test-decide-deploy.sh fails if gather-facts.sh drifts from this.
DEFAULT_REQUIRED_CHECKS='Build & test (./mvnw verify)|Guardrail hook tests|Secrets (Gitleaks)|SAST (Semgrep)|Dependency CVEs (OSV-Scanner)|Filesystem & IaC (Trivy)'
# Destructive-SQL regex (case-insensitive), same as check-merge-policy.sh (spec 024 AC3.5).
# test-decide-deploy.sh fails if check-merge-policy.sh drifts from this.
DESTRUCTIVE_SQL_REGEX='\b(DROP|RENAME|TRUNCATE)\b|DELETE\s+FROM|ALTER\s+COLUMN\b[^;]*\bTYPE\b'
