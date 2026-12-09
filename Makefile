ARTIFACTS_DIR ?= artifacts/phase0
PHASE ?= 0

.DEFAULT_GOAL := help
.PHONY: help check-hashes doctor doctor-phase1 trial

help:
	@echo "make check-hashes  Verify docs/BUDGET.sha256, docs/prune-rule.sha256, trials/arms/current/MANIFEST.sha256"
	@echo "make doctor        Preflight phase $(PHASE); writes $(ARTIFACTS_DIR)/doctor.json (ignored). Use PHASE=1 for strict."
	@echo "make doctor-phase1 Same as 'make doctor PHASE=1'."
	@echo "make trial         Dry-run trial: pinned tarball, prompt, transcript, stalls, leak audit, manifest (no agent)."

check-hashes:
	@sha256sum -c docs/BUDGET.sha256
	@sha256sum -c docs/prune-rule.sha256
	@cd trials/arms/current && sha256sum -c MANIFEST.sha256

doctor: check-hashes
	@ARTIFACTS_DIR="$(ARTIFACTS_DIR)" bash scripts/preflight.sh --phase "$(PHASE)"

doctor-phase1: check-hashes
	@ARTIFACTS_DIR="$(ARTIFACTS_DIR)" bash scripts/preflight.sh --phase 1

trial:
	@bash scripts/trial.sh
