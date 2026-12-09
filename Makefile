# Task runner. macOS ships GNU Make 3.81 with the Command Line Tools that
# `git clone` already needs, so these targets work before Nix exists. Keep each
# recipe a single command; anything longer belongs in a script.
#
# The flake is this Git checkout: `git add` new files before Nix can see them.
SHELL := /bin/bash

NIX := nix --extra-experimental-features 'nix-command flakes' --accept-flake-config
HOST := $(shell hostname -s)
HM_USER ?= $(shell id -un)-linux
ifeq ($(shell uname -s),Darwin)
SYSTEM := aarch64-darwin
CLOSURE := .\#darwinConfigurations.$(HOST).system
else
SYSTEM := $(subst arm64,aarch64,$(shell uname -m))-linux
CLOSURE := .\#homeConfigurations.$(HM_USER).activationPackage
endif

.DEFAULT_GOAL := help
.PHONY: help bootstrap build switch check test test-build test-all test-containers \
	fmt-diff format install-hooks lint update cache syncthing-id secrets-backup secrets-restore

help: ## List targets without changing the host
	@grep -E '^[a-z-]+:.*## ' $(firstword $(MAKEFILE_LIST)) | awk -F':.*## ' '{printf "  %-16s %s\n", $$1, $$2}'

bootstrap: ## Install Nix and prepare the age identity (first Mac activation too)
	bash ./bootstrap.sh

build: ## Build this host's configuration without activating it
	$(NIX) build $(CLOSURE) --no-link

ifeq ($(SYSTEM),aarch64-darwin)
switch: ## Apply this host's configuration (changes the host)
	sudo -H /run/current-system/sw/bin/darwin-rebuild switch --flake .#$(HOST)
	@[ ! -x /run/current-system/sw/bin/nh ] || { nohup sudo -n -H /run/current-system/sw/bin/nh clean all --keep 3 > ~/Library/Logs/nh-clean.log 2>&1 & }
else
switch:
	$$($(NIX) build $(CLOSURE) --no-link --print-out-paths)/activate
	! grep -qx ID=debian /etc/os-release || $(NIX) shell .#packages.$(SYSTEM).bootstrap-tools -c hosts/debian/apply.sh switch
endif

check: ## Evaluate the full platform matrix without building checks
	$(NIX) flake check --no-build --all-systems --show-trace

test: ## Execute all unit and integration assertions for this platform
	$(NIX) build .#checks.$(SYSTEM).all-assertions --print-build-logs --no-link

test-build: test ## Alias for test

test-all: check test ## Evaluate all platforms, then execute local assertions

test-containers: ## Boot the NixOS test VMs; requires usable Linux KVM
	$(NIX) build $(foreach t,smoke basic services packages,.#checks.$(SYSTEM).container-$(t)) --print-build-logs --no-link

fmt-diff: ## Show the formatter-check diff without modifying files
	$(NIX) build .#checks.$(SYSTEM).treefmt --print-build-logs --no-link

format: ## Format the working tree with the pinned formatter
	$(NIX) fmt

install-hooks: ## Install the pre-commit and pre-push hooks
	pre-commit install --hook-type pre-commit --hook-type pre-push

lint: ## Run every pre-commit hook
	pre-commit run --all-files

update: ## Update flake inputs
	$(NIX) flake update

cache: ## Build this host's closure and upload it to Cachix; never activates
	set -o pipefail; $(NIX) build $(CLOSURE) --json --no-link | jq -r '.[].outputs[]' | cachix push baleen-nix

syncthing-id: ## Record this Mac's Syncthing device ID in the host registry
	$(NIX) shell --inputs-from . nixpkgs#syncthing -c bash scripts/syncthing-register.sh $(HOST)

secrets-backup: ## Legacy plaintext SSH/GPG backup to backup.tar.gz
	bash scripts/secrets-archive.sh backup

secrets-restore: ## Restore backup.tar.gz into the home (overwrites matching files)
	bash scripts/secrets-archive.sh restore
