# Round 2 resolution proposal — frozen `f76e250`

Five reviewers returned 15 canonical contradictions, 2 new 2.1 contradictions (AC7 position
reset; static hazard vs pilot0 motion), and 2 new 2.2 risks (trigger-enter false-fail; moving
hazard). This proposal resolves the splits and freezes the fix list. No code has been changed.

Vote summary (2.1 / 2.2 / invalid):
- C01 5/0 — fix 2.1
- C02 5/0 — fix 2.1
- C03 5/0 — fix 2.1
- C04 0/5 — 2.2 (root↔game spec hash)
- C05 3/2 — fix 2.1 (AC manifest; do not rewrite historical pilot0)
- C06 2/2/1 — fix 2.1 (ignore generated games; 2.2 `check_scope` must inspect ignored content)
- C07 5/0 — fix 2.1
- C08 5/0 — fix 2.1
- C09 4/1 — fix 2.1
- C10 4/0/1 — fix 2.1
- C11 5/0 — fix 2.1
- C12 4/1 — fix 2.1
- C13 5/0 — fix 2.1; runtime batch/test guard + honest comment
- C14 3/0/2 — fix 2.1 (post-test console + test logs; report row scoped)
- C15 5/0 — fix 2.1
- N-AC7 position 2/0 — fix 2.1
- N-static hazard 1/0/4 — leave as 2.2 risk (template tests contact, not motion; pilot0 is historical)
- N-R2-1 trigger-enter — 2.2 risk

## Approved 2.1 fix list

| ID | Fix | Files |
|---|---|---|
| F01 | Commit the five cited evidence files + manifest + hashes; report cites tracked blobs | `artifacts/phase2/*`, `.gitignore` allowlist or force-add |
| F02 | `selfcheck.ok` requires input/URP/test/pipeline package versions; failures name them | `scaffold/Assets/Editor/AgentCommands.cs` |
| F03 | Atomic replace: `File.Replace(tmp,out,null)` when dest exists, else `File.Move`; no delete first | `scaffold/Assets/Scripts/RunProbe.cs`, report |
| F04 | Add `AC-MANIFEST.json` mapping AC1–AC7 → test method → semantic; 2.2 `check_trace` must read it; do not edit historical `specs/pilot0.json` | `scaffold/Assets/Tests/PlayMode/`, report |
| F05 | `make new` prints/records `spec_sha256` and `product`; writes `spec.sha256`; use committed `specs/pilot0.json` for the rerun | `scripts/new_game.sh`, report |
| F06 | AC3 presses arrows **and** WASD; AC2 presses Space (and Enter after reset); AC7 presses R and asserts `PlayerPosition == configured start` | `AcceptanceTests.cs`, report expected-red |
| F07 | Hash scaffold lock in `preflight.sh` and include it in `versions.match`/strict fatal; game lock remains 2.2 | `scripts/preflight.sh` |
| F08 | Add `scaffold/MANIFEST.sha256` and verify it in `make check-hashes`; report row points to it | `scaffold/MANIFEST.sha256`, `Makefile`, report |
| F09 | Report date 2026-12-09 UTC (local 2026-12-10 +0530) | `phase2.1-report.md` |
| F10 | Correct baseline rollback wording: tracked report/baseline are deleted by reset; ignored evidence survives until `rm` | `restart-baseline.md` |
| F11 | Hooks: keep `#if UNITY_EDITOR`, add `Application.isBatchMode` guard and comment “editor-compiled, batch/test-only”; verify PlayMode tests run batch | `GameRoot.cs`, report |
| F12 | Template sidecar `.sha256`, verify before copy, chmod game copy 0444, manifest includes it | `AcceptanceTests.cs.sha256`, `new_game.sh`, `scaffold/MANIFEST.sha256` |
| F13 | Post-test console capture + test-run logs; report row explicitly post-test and test logs grep clean | `artifacts/phase2/`, report |
| F14 | Add `games/` to `.gitignore`; 2.2 `check_scope` must inspect ignored game files | `.gitignore`, report |
| F15 | Add `spec.sha256` at `make new`; 2.2 `check_spec` compares root↔game | `new_game.sh`, report |
| F16 | AC7 asserts position reset (configured start, `Vector2.zero`) | `AcceptanceTests.cs` |
| F17 | ConfigTests C2 asserts `UniversalRP.asset` `m_RendererDataList` GUID equals `Renderer2D.asset` GUID (promoted by R1, low risk) | `ConfigTests.cs` |
| F18 | `make new` excludes `Temp/`, `obj/`, `.idea/`, `.vscode/` | `new_game.sh` |

Explicitly not fixed in 2.1 (with named 2.2 checks):
- C04: `check_spec.py` compares `games/<slug>/spec.json` sha256 to root `specs/<slug>.json`; edited spec fails.
- C06: `check_scope` inspects `git ls-files --others --ignored -- games/<slug>` plus filesystem; ignored games are not invisible.
- B01/B02/B03/B04/B05/B06/B07/B08/B09/B10/B11/B12/B13/B15 become 2.2 backlog checks; B14 (plan-folder status) needs separate owner approval.
- N-R2-1 trigger-enter fixture and N-static-hazard motion are 2.2 tests, not 2.1 changes.
- `specs/pilot0.json` stays historical; the template manifest is the semantic source.

## Verification after fixes

- Recompile 0 errors/0 warnings; EditMode C1–C5 (C2 upgraded) 5/5.
- PlayMode: AC1 passes; AC2/AC3/AC4/AC5/AC6/AC7 red on the empty scaffold for the expected
  input/contact reasons; report updates the expected-red list.
- `make new SLUG=pilot0` from committed spec; output records `spec_sha256`, `product`, AC hash,
  file count, no Library/Builds; run removed after capture.
- `make check-hashes` verifies scaffold manifest + template sidecar; `PACKAGES_LOCK` compared.
- Console captured after tests; test logs saved and checked for compiler errors.
- All evidence force-added; report and baseline corrected; commit on top of `f76e250`.

## Vote requested (round 3)

For each F01–F18 and each deferred item, answer only:
`ACCEPT` or `CHANGES: <ID> <what>`.
End with `PLAN: ACCEPT | CHANGES | BLOCK`. No new audit, no code edits, no re-listing.
