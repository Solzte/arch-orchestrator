# =============================================================================
#  Arch-Orchestrator :: Convenience targets
# -----------------------------------------------------------------------------
#  Thin wrapper around the scripts in ./scripts. Every target is non-magical;
#  read the source for `make -n <target>` to see what it expands to.
# =============================================================================

SHELL          := /usr/bin/env bash
.SHELLFLAGS    := -Eeuo pipefail -c
.DEFAULT_GOAL  := help

DEPLOY_DIR     := deploy
COMPOSE_FILE   := $(DEPLOY_DIR)/docker-compose.yml
ENV_FILE       := $(DEPLOY_DIR)/.env
COMPOSE        := docker compose --env-file $(ENV_FILE) -f $(COMPOSE_FILE)

# -- Self-documenting help ----------------------------------------------------
help: ## Print every target with its description.
	@awk 'BEGIN {FS = ":.*?## "} /^[a-zA-Z0-9_.-]+:.*?## / { \
		printf "  \033[1;36m%-14s\033[0m %s\n", $$1, $$2 \
	}' $(MAKEFILE_LIST)

# -- Bootstrap ----------------------------------------------------------------
setup: ## One-shot: prereq check, secret gen, build/pull (no start).
	@./scripts/setup.sh

bootstrap: ## Same as `setup --start`: brings the stack up after preparing.
	@./scripts/setup.sh --start

# -- Lifecycle ----------------------------------------------------------------
up: ## Start the stack (detached).
	@$(COMPOSE) up -d

down: ## Stop the stack (volumes are preserved).
	@$(COMPOSE) down

restart: ## Restart all services.
	@$(COMPOSE) restart

build: ## Rebuild local images (pulls fresh base layers).
	@$(COMPOSE) build --pull

pull: ## Pull all remote images.
	@$(COMPOSE) pull

ps: ## Show service status.
	@$(COMPOSE) ps

logs: ## Tail logs from every service.
	@$(COMPOSE) logs -f --tail=200

# -- Operations ---------------------------------------------------------------
backup: ## Take a hot MariaDB backup.
	@./scripts/backup.sh

monitor: ## One-shot dashboard.
	@./scripts/monitor.sh

watch: ## Live dashboard (5 s refresh).
	@./scripts/monitor.sh --watch 5

# -- Diagnostics --------------------------------------------------------------
config: ## Render the resolved compose configuration.
	@$(COMPOSE) config

validate: ## Validate the compose file syntax.
	@$(COMPOSE) config --quiet && echo "compose file OK"

shell-db: ## Open a mariadb shell as the application user.
	@$(COMPOSE) exec mariadb mariadb -u$$(grep ^MARIADB_USER $(ENV_FILE) | cut -d= -f2) -p$$(grep ^MARIADB_PASSWORD $(ENV_FILE) | cut -d= -f2) $$(grep ^MARIADB_DATABASE $(ENV_FILE) | cut -d= -f2)

shell-redis: ## Open a redis-cli authenticated to the cache.
	@$(COMPOSE) exec redis sh -c 'redis-cli -a "$$REDIS_PASSWORD"'

# -- Cleanup ------------------------------------------------------------------
clean: ## Remove stopped containers and dangling images (keeps volumes).
	@docker container prune -f
	@docker image prune -f

nuke: ## DESTRUCTIVE — stop the stack and remove ALL volumes (data loss).
	@$(COMPOSE) down -v --remove-orphans

.PHONY: help setup bootstrap up down restart build pull ps logs backup monitor watch config validate shell-db shell-redis clean nuke
