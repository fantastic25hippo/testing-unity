# Phase 2.2 report — verification layer (branch-level gate, 5/5 ACCEPT)

Date: 2026-12-10 UTC (local +0530).
Base: `eaa86ef`. Stage: Phase 2.2 verification layer. No gameplay and no Phase 3 work.

## Branch gate

Five visible implementers worked on disjoint branches; five visible critics were reused for
every round, each with exactly one distinct skill. The final synchronized round returned
**5/5 ACCEPT** with no unresolved contradiction.

| Branch | Final tip | Critic skill | Final verdict |
|---|---|---|---|
| A core gate | `894866af1d49a3cb60c2b52b482bb40227c1c279` | `be-superintelligent` | ACCEPT `2.2-BR-A-RF` |
| B play capture | `4826b35f9fd0dd8308df9b8d4d2bce45b7b832ef` | `be-ambitious` | ACCEPT `2.2-BR-B-RF` |
| C smoke | `de29dab8f01a82d280b3acc7a19b460abc67b814` | `earn-your-tokens` | ACCEPT `2.2-BR-C-RF` |
| D data checkers | `3eeccf5bbf1f60034e675d4a400e2561632ae4e1` | `be-delusional` | ACCEPT `2.2-BR-D-RF` |
| E scope/faults | `529b9a7068963f3fb75913bcabd894c37f5653d8` | `move-37` | ACCEPT `2.2-BR-E-RF` |

Full verdicts and fix rounds: `artifacts/phase2.2/review-ledger.md`.

**Actual canonical player:** executable
`acca1b8568202670d3dba8f06c2fc82be8e7d33b9674655ab3d6fbb4dd0eae59`, tree
`63f5f7ce52ec0457e7c6a6e7a0952692019095aed0da147663929af8420455ef`, 183 files,
build source `ae87482` (code tip `38c585a`), boot.config GUID
`f5ef2da0e4664511ada6a0285f0ffb44`. This is a true non-normalized build; the retired
`82a878ad…`, `924f4e50…` and `462213…` trees are stale/superseded only.

## Merge and freeze

- Merge commit: `b36cf49` (five reviewed branches, `--squash`).
- Fault acceptance commit: `f23d27c` (8/8 record).
- This report/evidence/manifest commit is the final HEAD of the stage.

## What was built

- `Makefile` targets: `test`, `build`, `play`, `smoke_player`, `verify`, `fault_accept`,
  and the seven checker targets; `make verify SLUG=<slug>` runs the full sequence.
- `scripts/verify.sh`: test (Editor closed) -> build (batch; waits for the success marker +
  provenance) -> play (live Editor + native player captures) -> smoke_player -> every
  checker. Failing phase prints `GATE <S-id> FAIL` and exits nonzero.
- `scripts/test.sh`: EditMode + PlayMode, project-scoped Editor lock, NUnit XML/logs,
  zero-test/no-XML/test-failure gates, fail-closed Editor log-family redaction.
- `scripts/build.sh`: StandaloneLinux64 batch build, success marker + provenance binding to
  `git HEAD`, artifact/tree hashes; no trust of the async CLI return alone.
- `scripts/play.sh` + `scripts/play_verify.sh`: live GUI Editor checks, then six native
  1920x1080 state captures (`title, play, win, restart_play, lose, restart`) + 20 s clip;
  no Editor Game-view upscale; S3 failure instead of fabricated states on the empty
  scaffold.
- `scripts/smoke_player.sh`: three 60 s native 1920x1080 runs, fresh nonce, no autostart,
  pointer parked, exactly one `state=Play`, p95 median-of-3 thresholds; full runs with
  named S8 zero-play failure on the empty scaffold.
- Checkers: `check_trace.py`, `check_scope.sh`, `check_docs.sh`, `check_spec.py`,
  `check_quality.py`, `check_toolchain.sh`, `check_evidence.py`.
- `unity/schemas/spec.schema.json`, `unity/schemas/quality.schema.json`,
  `unity/templates/quality.json`, and the 2.2 `specs/fixture.json` fields.
- `scripts/faults.json` + `scripts/fault_accept.sh`: 8/8 synthetic fault attribution,
  hash-bound to `unity/faults.accepted.json`; `--allow-synthetic` keeps synthetic evidence
  out of real acceptance mode.
- `scripts/check_scope.sh`: whole-tree tracked/staged/untracked/ignored gate with only
  `games/<slug>/**` allowed; `scripts/gen_phase2_2_manifest.py` for the top-level evidence
  manifest.

## Integrated gates (merged main)

| Gate | Result | Evidence |
|---|---|---|
| `make new SLUG=fixture` | 0 (71 files; no Library/Builds) | `integration/make-new.log` |
| `make verify SLUG=fixture` | 2 — stops at `GATE S1 FAIL: test` | `integration/make-verify.log` |
| EditMode | 5/5 passed | `integration/make-verify.log` |
| PlayMode | 1/7; AC2–AC7 red as required on the empty scaffold | `integration/make-verify.log` |
| `make check_docs` | 0 | `integration/check-docs.log` |
| `make check_toolchain SLUG=fixture` | 0 | `integration/check-toolchain.log` |
| `make check_spec SLUG=fixture` | 0 | `integration/check-spec.log` |
| `make check_quality SLUG=fixture` | 0 | `integration/check-quality.log` |
| `make check_trace SLUG=fixture` | 2 — AC2–AC7 red, expected | `integration/check-trace.log` |
| `make check_evidence SLUG=fixture` | 2 — no play captures on the empty scaffold, expected | `integration/check-evidence.log` |
| `make check_scope SLUG=fixture` (clean trial checkout) | 0 | `integration/clean-check-scope.log` |
| `make fault_accept --reaccept` | 0 — 8/8, accepted hash `31e7566c3be0…` | `integration/fault-accept.log` |
| `fault_accept --verify-only` | 0 — committed 8/8 record | `integration/fault-verify-only.log` |
| `make check-hashes` | 0 after report/manifest freeze | live verifier |

The development-repo `make check_scope` invocation exits 1 on pre-existing ignored Phase 0
artifacts (`artifacts/phase0.2/…`, `artifacts/phase0.5/…`, `artifacts/phase1/…`,
`trials/phase0/…`). The owner accepted the clean-trial-checkout proof for this stage; a
clean checkout with the archived tracked artifacts preserved passes (`GATE S1 PASS`). Phase
3 must run from a clean checkout, not the development tree with local ignored artifacts.

## Evidence

- `artifacts/phase2.2/core/**` — A test/build/verify evidence, actual build integrity,
  redaction and scope proofs.
- `artifacts/phase2.2/checkers/**` — D 47/47 selftests, positive/negative checker cases,
  synthetic fixture generator (synthetic-only, /tmp).
- `artifacts/phase2.2/play/**` — B live gate, native title, 20 s clip, named S3 evidence,
  artifact identity.
- `artifacts/phase2.2/smoke/**` — C three full 60 s runs, S8 zero-play evidence, canonical
  binding.
- `artifacts/phase2.2/faults/**` — E scope/fault/manifest evidence.
- `artifacts/phase2.2/integration/**` — the integrated command logs above.
- `artifacts/phase2.2/review-ledger.md` — every branch/fix/final-round verdict.
- `artifacts/phase2.2/MANIFEST.sha256` — live evidence manifest.
- `unity/faults.accepted.json` — hash-bound 8/8 acceptance record.

## Limits and residuals

- **Empty scaffold expected red:** `make verify` stops at AC2–AC7; it never passes. Six
  native state captures and a playable win/lose/restart sequence require Phase 3 gameplay.
  The native title capture and named S3 failure are real; no states were fabricated.
- **Full sequence not green on the empty scaffold:** test gate stops before build/play/
  smoke/checkers; each downstream gate is proven by the branch evidence and the 8/8 fault
  suite, not by a green empty-scaffold run.
- **30 fps threshold:** 33.35 ms is a documented measurement-rounding exception from the
  plan's displayed 33.3; 60 fps stays exact 16.7. Owner sign-off should be recorded before
  release acceptance.
- **Scope exception:** development-repo ignored Phase 0 artifacts are not part of the stage
  harness; clean-trial-checkout proof accepted by the owner. No historical evidence was
  deleted.
- **Token rotation:** tracked logs are redacted; raw historical copies remain in ignored
  local artifacts/checkpoint refs. The owner must rotate the Unity Hub token and must not
  mirror/bundle those refs.
- **Plan folder:** not edited. Plan-folder status updates require separate owner approval.
- **No push, no gameplay, no Phase 3 work.**
