# Architecture decision records

Short records of decisions that shape this repository: the context, the choice, and its
consequences. Agents read these before proposing structural change (see `CLAUDE.md`).
To change a decision, add a new ADR that supersedes the old one; do not rewrite history.

| # | Decision | Status |
|---|---|---|
| [0001](0001-spec-driven-development.md) | Spec-driven development: no spec, no code | Accepted |
| [0002](0002-trunk-based-development.md) | Trunk-based development with short-lived branches | Accepted |
| [0003](0003-agent-permission-model.md) | Agent permission model: least privilege, defence in depth | Accepted |
| [0004](0004-java-spring-boot-stack.md) | Java 21 and Spring Boot for the API | Accepted |
| [0005](0005-react-ui-served-by-spring-boot.md) | React UI built by Maven and served by Spring Boot | Accepted |
| [0006](0006-terraform-for-governance-and-hosting.md) | Terraform for GitHub governance, hosting and monitoring | Accepted |
| [0007](0007-render-free-tier-hosting.md) | Render free tier for staging and production | Accepted |
| [0008](0008-signed-images-deployed-by-digest.md) | Signed images, deployed by digest | Accepted |
| [0009](0009-unattended-production-deploys.md) | Production deploys and infrastructure applies run without an approval step | Accepted |

Template: Context, Decision, Consequences (positive and negative), Alternatives considered.
