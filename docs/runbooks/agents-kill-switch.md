# Runbook: turn the agents off (and on)

The repository variable `AGENTS_ENABLED` gates every agent workflow. Anything other than
`true` stops all agents at their next trigger. CI, security scans, releases and deploys keep
working, so people can carry on as normal.

**It does not stop the deploy gate.** If `gate_mode` is ever `agent` for deploys, also open an issue labelled
`autonomy-paused`: that makes every gate `human` until you close it. Today every gate is `human`.

## Off

```bash
gh variable set AGENTS_ENABLED --body false
```

or *Settings, Secrets and variables, Actions, Variables*. Then cancel any agent runs in
progress: *Actions*, filter by `Agent -`, cancel.

Use it when an agent misbehaves, during an incident or a security review, when usage limits
are close, or while changing guardrails.

## On

```bash
gh variable set AGENTS_ENABLED --body true
```

Terraform's `agents_enabled` sets the default on the next apply, so make a lasting change
there (through a PR).

## Narrower options

- One agent: disable its workflow (*Actions*, the workflow, *Disable workflow*).
- One issue: remove its `agent:*` label.
- Revoke the Claude subscription token (`CLAUDE_CODE_OAUTH_TOKEN`) for a hard stop.
