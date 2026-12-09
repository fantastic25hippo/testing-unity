.DEFAULT_GOAL := help
.PHONY: help doctor trial

help:
	@echo "make doctor  Check Unity CLI, auth, editors, display, disk, git (writes artifacts/phase0/doctor.json)"
	@echo "make trial   Pin HEAD as trials/phase0/tarball.tar.gz; write trials/phase0/PROMPT.txt (no agent launch)"

doctor:
	@bash scripts/preflight.sh

trial:
	@bash scripts/trial.sh
