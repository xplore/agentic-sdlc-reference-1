# Specs

Every change starts here. A spec turns an issue into **testable acceptance criteria** and a
design, *before* code exists. It is the best prompt you can give the Implementer, and the
checklist reviewers judge the code against.

Flow: issue → label `agent:spec` → spec PR → **human merges (Gate 1)** → label
`agent:implement` (added by the *Spec merged* workflow) → implementation PR.

**A spec on `main` is approved**, whatever its status line says: merging its PR is the approval.

Before you merge one, check that every test in its plan can run where the spec says, and that work in
human-owned paths is listed for a maintainer.

Name files `NNN-short-slug.md` (next free number). Start from `000-template.md`.
