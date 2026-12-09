#!/usr/bin/env bash
# Reproducible Phase 1.1 harness smoke agent: model + Unity in the controlled env.
set -euo pipefail
exec opencode run --auto --model opendesign/deepseek-v4.1-flash-eco \
  "Run the shell commands 'unity --version' and 'unity auth status --format json'. Then print exactly UNITY_OK and SMOKE. Do not modify any files."
