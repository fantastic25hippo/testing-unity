PHASE ?= 0
ifeq ($(PHASE),1)
ARTIFACTS_DIR ?= artifacts/phase1
else
ARTIFACTS_DIR ?= artifacts/phase0
endif
REPO_ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
TRIAL_REV ?= $(shell git rev-parse HEAD 2>/dev/null)
TRIAL_DIR ?= trials/phase0
SLUG ?=
SPEC ?= specs/$(SLUG).json
GAME = games/$(SLUG)
SCOPE_BASELINE ?= $(shell git rev-parse HEAD 2>/dev/null)

.DEFAULT_GOAL := help
.PHONY: help check-hashes doctor doctor-phase1 new trial trial-pinned require_slug \
        test build play smoke_player verify fault_accept check_trace check_scope \
        check_docs check_spec check_quality check_toolchain check_evidence

help:
	@echo "make check-hashes  Verify docs/BUDGET.sha256, docs/prune-rule.sha256, trials/arms/current/MANIFEST.sha256, scaffold/evidence manifests"
	@echo "make doctor        Preflight phase $(PHASE); writes $(ARTIFACTS_DIR)/doctor.json (ignored). PHASE=1 is strict."
	@echo "make doctor-phase1 Strict preflight; writes artifacts/phase1/doctor.json (ignored)."
	@echo "make new SLUG=...   Copy tracked scaffold + specs/SLUG.json to games/SLUG (no Library/Builds)."
	@echo "make test SLUG=...  EditMode + PlayMode with unity test; XML/logs in games/SLUG/evidence/tests."
	@echo "make build SLUG=... StandaloneLinux64 batch build to games/SLUG/Builds/SLUG.x86_64; waits for log marker + provenance."
	@echo "make play SLUG=...  Live Editor play + play_verify captures (scripts/play.sh)."
	@echo "make smoke_player SLUG=...  60 s player probe runs (scripts/smoke_player.sh)."
	@echo "make verify SLUG=... Full gate: test -> build -> play -> smoke_player -> every checker."
	@echo "make fault_accept   Hash-bound 8/8 fault attribution (scripts/fault_accept.sh)."
	@echo "make check_trace SLUG=...    AC template hash + passing-method gate."
	@echo "make check_scope SLUG=...    Whole-tree scope gate (SCOPE_BASELINE defaults to HEAD)."
	@echo "make check_docs    Agent-surface budget + HEAD hash gate."
	@echo "make check_spec SLUG=...     Spec schema/hash gate."
	@echo "make check_quality SLUG=...  Quality rubric/spec gate."
	@echo "make check_toolchain SLUG=... CLI/Editor/manifest/lock pin gate."
	@echo "make check_evidence SLUG=... Evidence aggregate gate."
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

require_slug:
	@if [ -z "$(SLUG)" ]; then echo "GATE S1 FAIL: missing SLUG (e.g. make verify SLUG=fixture)" >&2; exit 1; fi

test: require_slug
	@bash scripts/test.sh "$(GAME)"

build: require_slug
	@bash scripts/build.sh "$(GAME)"

play: require_slug
	@bash scripts/play.sh "$(GAME)"

smoke_player: require_slug
	@bash scripts/smoke_player.sh "$(GAME)"

verify: require_slug
	@SPEC="$(SPEC)" SCOPE_BASELINE="$(SCOPE_BASELINE)" bash scripts/verify.sh --game "$(GAME)"

fault_accept:
	@bash scripts/fault_accept.sh

check_trace: require_slug
	@python3 scripts/check_trace.py \
		--game "$(GAME)" \
		--spec "$(SPEC)" \
		--xml "$(GAME)/evidence/tests/playmode.xml" \
		--scaffold "$(REPO_ROOT)/scaffold"

check_scope: require_slug
	@bash scripts/check_scope.sh --game "$(GAME)" --repo "$(REPO_ROOT)" --baseline "$(SCOPE_BASELINE)"

check_docs:
	@bash scripts/check_docs.sh

check_spec: require_slug
	@python3 scripts/check_spec.py --spec "$(SPEC)" --game "$(GAME)"

check_quality: require_slug
	@python3 scripts/check_quality.py --quality "$(REPO_ROOT)/unity/templates/quality.json" --spec "$(SPEC)"

check_toolchain: require_slug
	@bash scripts/check_toolchain.sh "$(GAME)"

check_evidence: require_slug
	@python3 scripts/check_evidence.py --game "$(GAME)" --spec "$(SPEC)" --evidence "$(GAME)/evidence"

trial:
	@bash scripts/trial.sh --rev "$(TRIAL_REV)" --out-dir "$(TRIAL_DIR)"

trial-pinned:
	@bash scripts/trial.sh --rev "$(TRIAL_REV)" --out-dir "$(TRIAL_DIR)"
