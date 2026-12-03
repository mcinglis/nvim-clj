# nvim-clj development tasks.  `make help` lists them.
IMAGE ?= nvim-clj:dev
ENGINE ?= $(shell command -v docker || command -v podman)
VERSION ?= $(shell sed -n 's/^NVIM_CLJ_VERSION=//p' versions.env)

.PHONY: help lint test test-launcher test-install test-nvim test-local image test-image e2e checksums

help: ## Show this help
	@grep -E '^[a-z0-9-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-14s %s\n", $$1, $$2}'

lint: ## shellcheck all scripts
	shellcheck nvim-clj docker/entrypoint.sh scripts/install-tools.sh test/*.sh

test: lint test-launcher test-install test-local ## Fast tests that need no container image

test-launcher: ## Launcher unit tests (fake container engine)
	test/launcher_test.sh

test-install: ## Installer integrity tests (downloads ~8 MB)
	test/install_tools_test.sh

test-nvim: ## Integration suite against the local NVIM_APPNAME=nvim-clj install
	NVIM_APPNAME=nvim-clj NVIM_CLJ_USER_DIR=$(CURDIR)/test/fixtures/user \
	  nvim --headless -c 'luafile test/nvim/run.lua'

test-local: ## `nvim-clj --local` from an empty HOME (downloads ~250 MB)
	test/local_mode_test.sh

image: ## Build the image as $(IMAGE)
	$(ENGINE) build --build-arg NVIM_CLJ_VERSION=$(VERSION) -t $(IMAGE) .

test-image: ## Integration suite inside the image, via the launcher
	NVIM_CLJ_IMAGE=$(IMAGE) ./nvim-clj --exec env NVIM_CLJ_USER_DIR=$(CURDIR)/test/fixtures/user \
	  nvim --headless -c 'luafile test/nvim/run.lua'

e2e: ## Launcher + image end-to-end tests (TUI tests need tmux)
	NVIM_CLJ_IMAGE=$(IMAGE) test/e2e_container.sh

checksums: ## Print SHA256 lines for the versions in versions.env
	scripts/install-tools.sh --print-checksums
