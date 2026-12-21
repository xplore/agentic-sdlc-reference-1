# Agentic SDLC Reference Platform

A working reference for an **AI-agent-driven software development lifecycle**. Claude Code agents plan, build, test, review, document and release a sample app, while humans approve the spec, the merge and the production deploy.

> **Status:** in progress (phases 1–2 of 9 done: sample app and CI quality/security gates). Read the plan in [docs/proposal/PROPOSAL-agentic-sdlc.md](docs/proposal/PROPOSAL-agentic-sdlc.md) (Word copy: [docs/word/](docs/word/)).

![Ecosystem overview](docs/architecture/rendered/01-ecosystem-overview.svg)

## Quick start

Prerequisites: JDK 21 and Docker. Maven and Node are downloaded automatically.

```bash
make verify   # ./mvnw verify: build UI + API, run every quality gate
make up       # build the image, start app + Postgres at http://localhost:8080
make e2e      # Playwright browser tests against the running stack
make down     # stop everything
```

Run `make help` to list all targets.

- UI: http://localhost:8080
- API docs: http://localhost:8080/swagger-ui.html
- Health: http://localhost:8080/actuator/health

## Repository map

| Path | What |
|---|---|
| `app/` | Spring Boot API (Java 21): domain, application, persistence, web layers |
| `web/` | React + TypeScript UI, built by Maven and served by the app |
| `docs/architecture/` | Colour-coded Mermaid diagrams (sources + rendered SVG/PNG) |
| `docs/proposal/` | Platform proposal and decisions |
| `docs/word/` | Word (.docx) copies of all docs |
| `docs/linkedin/` | LinkedIn post and project entry |
| `tools/docs/` | `render-diagrams.sh`, `build-word.sh` |

## Docs tooling

```bash
tools/docs/render-diagrams.sh   # docs/architecture/*.mmd → rendered/*.svg + *.png
tools/docs/build-word.sh        # docs/**/*.md → docs/word/*.docx
```

Both use a local Chrome or Chromium; set `CHROME_PATH` to point at one.
