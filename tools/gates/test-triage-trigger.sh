#!/usr/bin/env bash
# Triage runs for issues by people with write access and by our own agents (claude[bot]), and for nobody else.
# Evaluates the workflow's real `if:` for each kind of author. Run from the repo root.
set -euo pipefail
python3 -I - .github/workflows/agent-triage.yml <<'PY'
import json, re, sys
text = open(sys.argv[1]).read()
cond = re.search(r"^    if: >-\n((?:      .*\n)+)", text, re.M).group(1)

def runs(login, assoc, event="issues", enabled="true"):
    values = {"vars.AGENTS_ENABLED": enabled, "github.event_name": event,
              "github.event.issue.user.login": login, "github.event.issue.author_association": assoc}
    expr = re.sub(r"contains\(fromJSON\('(.*?)'\), ([\w.]+)\)",
                  lambda m: repr(values[m[2]] in json.loads(m[1])), cond)
    for name, value in values.items():
        expr = expr.replace(name, repr(value))
    return eval(" ".join(expr.replace("&&", " and ").replace("||", " or ").split()), {"__builtins__": {}})

cases = [("alice", "OWNER", True), ("bob", "COLLABORATOR", True), ("claude[bot]", "CONTRIBUTOR", True),
         ("claude[bot]", "NONE", True), ("stranger", "NONE", False), ("stranger", "CONTRIBUTOR", False),
         ("dependabot[bot]", "CONTRIBUTOR", False), ("claude", "NONE", False)]
for login, assoc, want in cases:
    if runs(login, assoc) != want:
        sys.exit(f"FAIL: triage for {login} ({assoc}) should be {want}")
if runs("claude[bot]", "NONE", enabled="false") or not runs("", "", event="workflow_dispatch"):
    sys.exit("FAIL: kill switch or manual run")
if text.count('allowed_bots: "claude[bot]"\n') != 1:
    sys.exit("FAIL: the action must accept claude[bot], and only that bot")
print("triage accepts maintainers and our own agents only")
PY
