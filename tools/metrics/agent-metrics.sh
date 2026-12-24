#!/usr/bin/env bash
# Weekly outcome metrics for the agentic SDLC, as Markdown on stdout.
# Usage: GH_TOKEN=... tools/metrics/agent-metrics.sh <owner/repo> [days]
# Needs: gh, jq. Read-only.
set -euo pipefail

repo="${1:?owner/repo required}"
days="${2:-7}"
since=$(date -u -d "-${days} days" +%Y-%m-%dT%H:%M:%SZ)
since_day=${since%%T*}

# Pull requests from agent branches (claude/*) updated in the window
prs=$(gh api "repos/${repo}/pulls?state=all&sort=updated&direction=desc&per_page=100" |
  jq --arg s "${since}" '[.[] | select(.head.ref | startswith("claude/")) | select(.updated_at >= $s)
    | {createdAt: .created_at, mergedAt: .merged_at, closedAt: .closed_at,
       state: (if .merged_at != null then "MERGED" elif .state == "closed" then "CLOSED" else "OPEN" end),
       labels: [.labels[].name]}]')

opened=$(jq --arg s "${since}" '[.[] | select(.createdAt >= $s)] | length' <<<"${prs}")
merged=$(jq --arg s "${since}" '[.[] | select(.mergedAt != null and .mergedAt >= $s)] | length' <<<"${prs}")
rejected=$(jq --arg s "${since}" '[.[] | select(.state == "CLOSED" and .closedAt >= $s)] | length' <<<"${prs}")
handoffs=$(jq '[.[] | select(.labels | index("needs-human"))] | length' <<<"${prs}")
median_hours=$(jq --arg s "${since}" '
  [.[] | select(.mergedAt != null and .mergedAt >= $s)
       | ((.mergedAt | fromdateiso8601) - (.createdAt | fromdateiso8601)) / 3600]
  | sort | if length == 0 then "n/a" else (.[length / 2 | floor] | . * 10 | round / 10 | tostring) end' -r <<<"${prs}")
decided=$((merged + rejected))
merge_rate="n/a"
((decided > 0)) && merge_rate="$((100 * merged / decided))%"

# CI-fixer attempts in the window
ci_fixes=$(gh api "repos/${repo}/commits?since=${since}&per_page=100" --paginate \
  --jq '[.[] | select(.commit.message | contains("[ci-fix]"))] | length' 2>/dev/null |
  jq -s 'add // 0')

echo "## Agentic SDLC metrics: last ${days} days (since ${since_day})"
echo
echo "### Agent pull requests"
echo
echo "| Metric | Value |"
echo "|---|---|"
echo "| Opened by agents | ${opened} |"
echo "| Merged by a human | ${merged} |"
echo "| Closed without merge | ${rejected} |"
echo "| Merge rate | ${merge_rate} |"
echo "| Median hours open to merge | ${median_hours} |"
echo "| Handed off (needs-human) | ${handoffs} |"
echo "| CI-fixer commits | ${ci_fixes} |"
echo

echo "### Agent workflow runs"
echo
echo "| Workflow | Runs | Succeeded | Failed |"
echo "|---|---|---|---|"
for wf in agent-triage agent-spec agent-implement agent-review agent-mention agent-ci-fixer agent-docs agent-ops; do
  runs=$(gh api "repos/${repo}/actions/workflows/${wf}.yml/runs?created=%3E%3D${since_day}&per_page=100" \
    --jq '[.workflow_runs[] | {conclusion}]' 2>/dev/null || echo '[]')
  total=$(jq '[.[] | select(.conclusion != "skipped")] | length' <<<"${runs}")
  ok=$(jq '[.[] | select(.conclusion == "success")] | length' <<<"${runs}")
  failed=$(jq '[.[] | select(.conclusion == "failure" or .conclusion == "timed_out")] | length' <<<"${runs}")
  echo "| ${wf} | ${total} | ${ok} | ${failed} |"
done
echo

echo "### Delivery (DORA-style)"
echo
echo "| Environment | Deployments | Failed | Change failure rate |"
echo "|---|---|---|---|"
for env in staging production; do
  ids=$(gh api "repos/${repo}/deployments?environment=${env}&per_page=100" 2>/dev/null |
    jq -r --arg s "${since}" 'if type == "array" then .[] | select(.created_at >= $s) | .id else empty end' || true)
  total=0
  failed=0
  for id in ${ids}; do
    state=$(gh api "repos/${repo}/deployments/${id}/statuses" --jq '.[0].state // "unknown"')
    case "${state}" in
      success) total=$((total + 1)) ;;
      failure | error) total=$((total + 1)) && failed=$((failed + 1)) ;;
      *) ;;
    esac
  done
  rate="n/a"
  ((total > 0)) && rate="$((100 * failed / total))%"
  echo "| ${env} | ${total} | ${failed} | ${rate} |"
done
echo
# Gate decisions (shadow): one "Gate decision (shadow)" comment per claude/* PR (spec 016)
shadow='[]'
for n in $(gh api "repos/${repo}/pulls?state=closed&sort=updated&direction=desc&per_page=100" |
  jq -r --arg s "${since}" '.[] | select(.head.ref | startswith("claude/")) | select(.updated_at >= $s) | .number'); do
  comment=$(gh api "repos/${repo}/issues/${n}/comments?per_page=100" --paginate 2>/dev/null |
    jq -s '[add // [] | .[] | select(.body | contains("Gate decision (shadow)"))] | last // empty')
  [[ -z "${comment}" ]] && continue
  pr=$(gh api "repos/${repo}/pulls/${n}")
  at=$(jq -r .created_at <<<"${comment}")
  reworked=$(gh api "repos/${repo}/pulls/${n}/commits?per_page=100" --paginate |
    jq -s --arg at "${at}" '[add // [] | .[] | select(.commit.committer.date > $at)] | length > 0')
  shadow=$(jq --argjson pr "${pr}" --argjson c "${comment}" --argjson r "${reworked}" '. + [{
    state: (if $pr.merged_at != null then "MERGED" else "CLOSED" end), labels: [$pr.labels[].name],
    decision: ($c.body | capture("(?i)decision[^a-z]*(?<d>request-changes|approve|escalate)").d // null),
    reworked: $r}]' <<<"${shadow}")
done
"$(dirname "$0")/shadow-section.sh" <<<"${shadow}"

echo "_Generated by tools/metrics/agent-metrics.sh. Definitions: docs/guides/metrics.md._"
