# Phase 2.2 Agent A — core gate and integration

Branch: `t3/phase2-2-core-gate` (base `eaa86ef`).
Code tip: `38c585ae72cf2d220cdbdff0d3d81eedae42dac3`.
Evidence-generation checkout: `ae874822a5b48d78361c68d8adb569c4a01df7ba`
(evidence-only commits on top of the code tip).
This evidence-only commit adds no code: `Makefile` and `scripts/` are unchanged
from `38c585a`. Build provenance binds to the actual checkout
`ae87482` at build time.

## Actual canonical player (true, non-normalized build)

- Executable sha256: `acca1b8568202670d3dba8f06c2fc82be8e7d33b9674655ab3d6fbb4dd0eae59`
- Tree sha256: `63f5f7ce52ec0457e7c6a6e7a0952692019095aed0da147663929af8420455ef`
- Files: `183`
- Build source revision: `ae874822a5b48d78361c68d8adb569c4a01df7ba`
- Preserved copy: `/tmp/opencode/phase2.2-core-player-38c585a-actual/fixture/`

This is the unmodified output of `make build SLUG=fixture`; no post-build patch or
normalization was applied. `fixture_Data/boot.config` has the actual emitted
`build-guid=f5ef2da0e4664511ada6a0285f0ffb44`.
`build-script.log`, `build.json`, `artifact.json`, and the preserved copy all report
`63f5f7ce...`. The previous `462213` tree was produced by manually resetting the
`boot.config` GUID; it is **rejected and not canonical**. See
[build-integrity.txt](/home/sahil/.t3/worktrees/testing-unity/t3-392a8969-3793d46a1192a9a6/artifacts/phase2.2/core/build-integrity.txt)
and [canonical-player.txt](/home/sahil/.t3/worktrees/testing-unity/t3-392a8969-3793d46a1192a9a6/artifacts/phase2.2/core/canonical-player.txt).

B/C must re-bind to the actual `63f5f7ce...` tree.

## What is implemented

- `make verify SLUG=<slug>` is real: `scripts/verify.sh --game games/<slug>` runs
  test (Editor closed) -> build (batch; waits for `Build Finished, Result: Success` and
  provenance) -> play (`scripts/play.sh`) -> `smoke_player` -> every checker
  (`check_trace`, `check_scope`, `check_docs`, `check_spec`, `check_quality`,
  `check_toolchain`, `check_evidence`).
- Every failing phase prints `GATE <S-id> FAIL` and exits non-zero. Missing `SLUG` fails
  named `S1`. A failing test phase stops `verify` before build/play/smoke/checkers.
- `scripts/test.sh` refuses an Editor lock on the same project, runs EditMode + PlayMode
  in batch, keeps NUnit XML and redacted logs, and fails on missing XML, zero tests,
  redaction failure, or any failing test.
- `scripts/build.sh` builds `StandaloneLinux64` to
  `games/<slug>/Builds/<slug>.x86_64`, waits for the log marker + provenance, validates
  outcome/exit/target/editor/output **and binds provenance to git HEAD**, then records
  artifact hashes from the actual output.
- `scripts/check_docs.sh` parses `docs/BUDGET`, enforces per-file/active ceilings and the
  contract/overflow increments, pins BUDGET/prune-rule to HEAD, and additionally pins
  the immutable Phase 0.2 BUDGET hash plus its registered totals.
- `scripts/check_toolchain.sh` compares `unity/versions.env` with `ProjectVersion.txt`,
  `unity --version`, the manifest, the lock, and the Input System-only setting; a
  `activeInputHandler != 1` legacy input mode fails named `S4`.
- `scripts/gate_lib.sh` provides project-scoped Editor detection, NUnit summaries,
  fail-closed token redaction, and Editor log-family cleanup.

## Security fix — Editor log family on failure

- `gate_lib.sh` adds `clean_editor_logs` (deletes `Editor*.log`, including
  `Editor-prev.log`) and `sibling_redaction_failure` (removes unsafe CLI/stderr siblings
  and the entire source family).
- `test.sh` cleans the source family at the start of every mode; on CLI/stderr redaction
  failure it calls `sibling_redaction_failure` before returning 1; `safe_editor_log`
  redacts both `Editor.log` and `Editor-prev.log` and cleans the family on any failure.
- `build.sh` cleans the source family before the build and in the evidence-redaction
  failure branch; the source block redacts/deletes both `Editor.log` and
  `Editor-prev.log`.
- Proof: `redaction-proof.txt` asserts `source_editor_log_family_absent=true`;
  `redaction-selftest/sibling-failure/selftest.out` makes the CLI sibling unreadable
  (`redact_or_fail_exit=1`) and confirms `source_editor_log_family_absent=true` and
  `sibling_cli_absent=true`.

## Retained fixes

1. Fail-closed redaction with blank-line/adjacent-flag arming and residual post-scan.
2. Build provenance bound to git HEAD (`source.vcs=git`, `source.revision=HEAD`;
   `source.dirty` informational; `build.json.source_revision` asserted equal).
3. Immutable Phase 0.2 docs baseline `d3f465...` plus registered totals.
4. Verify integration: `PYTHONDONTWRITEBYTECODE=1`, stale meta removed, current
   `in_progress` meta before `check_evidence`, phases TSV outside evidence and deleted.
5. M3 scope baseline: `SCOPE_BASELINE` default HEAD, validated, exported, recorded in
   `verify-meta.json`, passed as `--baseline` to check_scope.
6. M5 legacy input rejection: `activeInputHandler` must be exactly `1`.

## Evidence-generation proof (at checkout `ae87482`, code tip `38c585a`)

| Command | Exit | Result |
|---|---:|---|
| `bash scripts/test.sh games/fixture` | 1 | EditMode 5/5 pass; PlayMode 1/7 pass, AC2–AC7 fail; `Editor*.log` family absent; logs redacted |
| `make build SLUG=fixture` | 0 | true build; artifact sha256 `acca1b85...`; tree `63f5f7ce...`; 183 files; no normalization |
| `bash scripts/check_docs.sh` | 0 | baseline `d3f465...`; per_task 1,321/3,000 B |
| `bash scripts/check_toolchain.sh games/fixture` | 0 | CLI 1.3.0, Editor 6000.6.12f1, lock `31f4cd39...` |
| `bash scripts/check_toolchain.sh scaffold` | 0 | scaffold passes |
| `make test SLUG=fixture` | 2 | stops at the AC/test gate |
| `make verify SLUG=fixture` | 2 | `GATE S1 FAIL: test`; meta `git_head=ae87482`, `scope_baseline=ae87482` |
| `SCOPE_BASELINE=38c585a make verify SLUG=fixture` | 2 | explicit override; meta `scope_baseline=38c585a` |
| `make check_docs` | 0 | baseline pinned |
| `make check_toolchain SLUG=fixture` | 0 | pass |
| `make verify` (no SLUG) | 2 | `GATE S1 FAIL: missing SLUG` |
| `make new SLUG=pilot0` | 2 | divergence refusal |
| `make check-hashes` | 0 | scaffold/evidence/lock/test logs OK |
| E `check_scope.sh --baseline ae87482` | 0 | `GATE S1 PASS` |
| E `check_scope.sh --baseline 38c585a` | 1 | `GATE S1 FAIL` out-of-scope committed evidence drift |
| legacy-input synthetic copy | 1 | `GATE S4 FAIL` |
| redaction self-test | 0 | five `[REDACTED]` markers, zero token matches |
| sibling-failure self-test | 1 | `redact_or_fail_exit=1`, source family and CLI absent |
| redaction fail-closed test | 1 | `GATE S1 FAIL` on unwritable file |

`make verify` must not pass on the empty scaffold; it stops at the test gate. Play/smoke
were not run in this worktree because Agent B/C scripts are not merged here.

## Whitespace and evidence hygiene

- Trailing whitespace was stripped from the committed `build/build.log`,
  `tests/editmode.log`, and `tests/playmode.log` copies only; semantic content is
  unchanged.
- `MANIFEST.sha256` and `CODE.sha256` are regenerated from the final files, never
  hand-edited.
- `git diff --check eaa86ef..HEAD` remains 0; the exact result is reported in the
  handoff message.

## Evidence files

- `tests/` — direct `bash scripts/test.sh games/fixture` run.
- `build/` — actual `make build SLUG=fixture` run (`build.json`, `build.log`,
  `provenance.json`, `build-response.json`, `artifact.json`, `build-script.log`).
- `verify-meta.json` — default `make verify` at `ae87482`;
  `verify-meta-explicit.json` — explicit `SCOPE_BASELINE=38c585a` run.
- `runs/`, `scope-baseline-proof/`, `legacy-input-selftest/`, `redaction-selftest/`.
- `redaction-proof.txt`, `provenance-binding.txt`, `docs-baseline.txt`,
  `verify-integration.txt`, `scope-baseline-proof.txt`, `canonical-player.txt`,
  `build-integrity.txt`.
- `CODE.sha256` — hashes of the code blobs at the evidence-generation tip.
- `MANIFEST.sha256` — hashes every file in this directory except itself.

## Open risks / handoff notes

- `check_evidence.py` (Agent D) and B/C/E scripts are not in this branch; `verify` invokes
  them after merge. `verify` writes an `in_progress` meta before `check_evidence`.
- The check_scope baseline proof used E's read-only script from its worktree; after merge,
  E's final script must retain the `--baseline` interface.
- The actual canonical tree is `63f5f7ce...`; B/C must re-bind. The earlier normalized
  `462213` tree is explicitly rejected.
- `docs/BUDGET` has no row for an optional `unity/schemas/evidence.schema.json`; the doc
  checker allows unlisted `unity/schemas/*.json` only at the 1,500 B schema cap.
- `games/` is not ignored at `eaa86ef`; generated output was removed before commit.
- `make check-hashes` still runs Agent E's `scripts/check_manifests.sh`; the top-level
  Phase 2.2 manifest and `unity/faults.accepted.json` remain post-merge tasks.
- No push, no PR, no merge, no mirror/bundle.
