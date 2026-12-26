# Convenience targets. Every target wraps a command you can also run directly.
.PHONY: help verify format build image up down e2e diagrams word bootstrap

help:            ## Show targets
	@grep -E '^[a-z-]+:.*##' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-10s %s\n", $$1, $$2}'

verify:          ## Build UI + API and run every quality gate
	./mvnw -B verify

format:          ## Auto-fix Java and UI formatting
	./mvnw -B -q spotless:apply -pl app
	cd web && npx prettier --write src

build:           ## Package the JAR without tests
	./mvnw -B -DskipTests package

image: build     ## Build the Docker image taskflow:local
	docker build -f deploy/Dockerfile -t taskflow:local .

up: image        ## Run app + Postgres at http://localhost:8080
	deploy/local-env.sh
	docker compose -f deploy/docker-compose.yml up -d --wait

down:            ## Stop the local stack
	deploy/local-env.sh
	docker compose -f deploy/docker-compose.yml down -v

e2e:             ## Run Playwright E2E tests against E2E_BASE_URL (default: local stack)
	./mvnw -B -Pe2e verify -pl e2e -De2e.baseUrl=$${E2E_BASE_URL:-http://localhost:8080}

diagrams:        ## Render docs/architecture/*.mmd to SVG + PNG
	tools/docs/render-diagrams.sh

word:            ## Build Word copies of all docs into docs/word/
	tools/docs/build-word.sh

bootstrap:       ## One-time: save secrets/variables and run the first terraform apply
	infra/bootstrap.sh
