PHASE ?= 0
ifeq ($(PHASE),1)
ARTIFACTS_DIR ?= artifacts/phase1
else
ARTIFACTS_DIR ?= artifacts/phase0
endif
TRIAL_REV ?= $(shell git rev-parse HEAD 2>/dev/null)
TRIAL_DIR ?= trials/phase0
SLUG ?=
SPEC ?=

.DEFAULT_GOAL := help
.PHONY: help check-hashes doctor doctor-phase1 new trial trial-pinned

help:
	@echo "make check-hashes  Verify docs/BUDGET.sha256, docs/prune-rule.sha256, trials/arms/current/MANIFEST.sha256"
	@echo "make doctor        Preflight phase $(PHASE); writes $(ARTIFACTS_DIR)/doctor.json (ignored). PHASE=1 is strict."
	@echo "make doctor-phase1 Strict preflight; writes artifacts/phase1/doctor.json (ignored)."
	@echo "make new SLUG=...   Copy tracked scaffold + specs/SLUG.json to games/SLUG (no Library/Builds)."
	@echo "make trial         Dry-run trial at TRIAL_REV=$(TRIAL_REV), output $(TRIAL_DIR) (ignored). Refuses to overwrite a hash-named tarball."
	@echo "make trial-pinned  Same as trial, for an explicit TRIAL_REV pin."

check-hashes:
	@sha256sum -c docs/BUDGET.sha256
	@sha256sum -c docs/prune-rule.sha256
	@cd trials/arms/current && sha256sum -c MANIFEST.sha256
	@bash scripts/check_manifests.sh

doctor: check-hashes
	@ARTIFACTS_DIR="$(ARTIFACTS_DIR)" bash scripts/preflight.sh --phase "$(PHASE)"

doctor-phase1: check-hashes
	@ARTIFACTS_DIR=artifacts/phase1 bash scripts/preflight.sh --phase 1

new:
	@SPEC="$(SPEC)" bash scripts/new_game.sh "$(SLUG)"

trial:
	@bash scripts/trial.sh --rev "$(TRIAL_REV)" --out-dir "$(TRIAL_DIR)"

trial-pinned:
	@bash scripts/trial.sh --rev "$(TRIAL_REV)" --out-dir "$(TRIAL_DIR)"
