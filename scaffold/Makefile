.PHONY: setup lint type test ci dev gen-client models fmt gold up down logs

setup:
	cd backend && uv sync --all-extras
	cd frontend && npm ci
	pre-commit install

fmt:
	cd backend && ruff format . && ruff check --fix .
	cd frontend && npx prettier --write src

lint:
	cd backend && ruff check . && ruff format --check . && lint-imports
	cd frontend && npx eslint src

type:
	cd backend && mypy ocr_core evaluation app
	cd frontend && npx tsc --noEmit

test:
	cd backend && pytest -m "not gold" --cov=ocr_core --cov=evaluation --cov=app --cov-report=term-missing
	cd frontend && npx vitest run

gold:
	cd backend && pytest -m gold

gen-client:
	cd backend && python -m app.export_openapi ../frontend/openapi.json
	cd frontend && npx openapi-typescript openapi.json -o src/api/schema.d.ts

ci: lint type test

models:
	cd backend && python -m scripts.download_models

dev:
	docker compose -f deploy/docker-compose.yml up --build

up:
	docker compose -f deploy/docker-compose.yml up -d

down:
	docker compose -f deploy/docker-compose.yml down

logs:
	docker compose -f deploy/docker-compose.yml logs -f --tail=100
