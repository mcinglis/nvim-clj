# nvim-clj development tasks.  `make help` lists them.
# The image ./nvim-clj builds and runs from this checkout.
IMAGE ?= nvim-clj:local

.PHONY: help install lint test test-launcher test-install test-nvim test-local image test-image e2e checksums

help: ## Show this help
	@grep -E '^[a-z0-9-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-14s %s\n", $$1, $$2}'

install: ## Put `nvim-clj` on your PATH (~/.local/bin), as a symlink to this checkout
	./nvim-clj --install

lint: ## shellcheck all scripts
	shellcheck nvim-clj docker/entrypoint.sh scripts/install-tools.sh test/*.sh

test: lint test-launcher test-install ## Fast tests (no container image, ~8 MB download)

test-launcher: ## Launcher unit tests (fake container engine)
	test/launcher_test.sh

test-install: ## Installer integrity tests (downloads ~8 MB)
	test/install_tools_test.sh

test-nvim: ## Integration suite against the local NVIM_APPNAME=nvim-clj install
	NVIM_APPNAME=nvim-clj NVIM_CLJ_USER_DIR=$(CURDIR)/test/fixtures/user \
	  nvim --headless -c 'luafile test/nvim/run.lua'

test-local: ## `nvim-clj --local` from an empty HOME (downloads ~250 MB)
	test/local_mode_test.sh

image: ## Rebuild the local image now (./nvim-clj also does this when needed)
	./nvim-clj --build

test-image: ## Integration suite inside the local image, with this checkout's config
	./nvim-clj --exec env NVIM_CLJ_USER_DIR=$(CURDIR)/test/fixtures/user \
	  nvim --headless -c 'luafile test/nvim/run.lua'

e2e: image ## Launcher + image end-to-end tests (TUI tests need tmux)
	NVIM_CLJ_IMAGE=$(IMAGE) test/e2e_container.sh

checksums: ## Print SHA256 lines for the versions in versions.env
	scripts/install-tools.sh --print-checksums
