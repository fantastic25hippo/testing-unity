# Phase 0.1 report

Status: **GREEN for Phase 1 with preconditions**
Date: 2026-12-09
Repo: `/home/sahil/Desktop/games/AI(games)/testing-unity`

- Phase 0.1 code commit: `2912a8e817715e3257f861a65f4ca85b97716d7d` — "Phase 0.1: review fixes" (tree `cb667f7654ed5d33a5f91d81e387b0ad6a743fcd`).
- This report is added by a follow-up commit; identify it with `git log -1 --format=%H -- artifacts/phase0/report.md`.
- Phase 0.5 disposable project: created, probed, built, closed, removed. No project remains in the repo or in `/tmp/opencode/exit6-probe`.

The status is conditional because the strict preflight has one remaining fatal gate, `auth_session_stale`. Exit 6 and StandaloneLinux64 both passed; the trial dry-run, leak audit, hashes, and clean-tree doctor all pass.

## Phase 0.1 fixes

- **Budget ledger:** `total = per_task + always-loaded prose`; `always-loaded` is AGENTS.md (450) when retained or policy.json (100) when D3 deletes AGENTS. Totals: with_AGENTS 450/3000/3450, contract 4050, overflow 4550; without_AGENTS 0/100/3000/3100, contract 3700, overflow 4200.
- **Prune rule:** minimal = required data + AGENTS if retained; if D3 wins, minimal = D (data-only). Honest metric now uses 100 B policy always / 3,100 B per task for the D3-win case.
- **versions.env:** four lines, pinned to CLI 1.3.0, Editor 6000.6.12f1, StandaloneLinux64, and the Phase 0.5 `packages-lock.json` hash.
- **PII:** `unity/environment.md` now says "signed-in account (redacted)"; archive copy updated; archive manifest regenerated from inside `trials/arms/current`.
- **Preflight:** `--phase 1` strict mode adds auth freshness, license, pinned Editor/location, Linux64 support/target, doctor checks, xdpyinfo, loopback Pipeline, versions.env, tools, disk-cap, and clean-tree gates.
- **Hashes:** `make check-hashes` verifies BUDGET, prune-rule, and the archive manifest; `make doctor` depends on it.
- **Artifacts:** `artifacts/` and `trials/phase0/` are ignored. Doctor writes ignored JSON; `make doctor` leaves `git status --porcelain` empty.
- **Trial harness:** pinned agent-surface tarball, neutral prompt, controlled `env -i`, fresh seeded HOME, network namespace with loopback only, transcript, stalls, leak audit, manifest; dry-run default, `--agent` optional.
- **Recovery:** phase 0 note corrected to `EDITOR_NOT_RUNNING`; phase 1 implements fence/8/15/18/Safe Mode probe intents and sets `contract_trigger` only after preflight green + scaffold.
- **Phase 0.5:** exit-6 and one StandaloneLinux64 build executed in a disposable project, then closed and deleted.

## Key hashes

| Artifact | SHA256 |
|---|---|
| `docs/BUDGET` | `305d9ca93317dbe0d867e7ede5374bc1509869fa896d5471562f6ad217e2ed7c` |
| `docs/prune-rule.md` | `639e9db9423955b13af98caf2c8181081e2d55413387fdcda75423256c7c93b8` |
| `trials/arms/current/MANIFEST.sha256` | `e0a2499a08e63fd9d535cff6a37ef7a1d204284aa67ade87a61fcd3dcc1583a0` |
| `unity/versions.env` | `718872c1e0915054c83837e98ae9081e3d6bb3fb903b0c18bafe500ec7e498e0` |
| `specs/pilot0.json` | `a5d43ed9e79f0261659e3529d7f4bc9beb707f4846b730aa3434111e97ace861` |
| `scripts/preflight.sh` | `adbd2c1f16f7ae02627b8035c986b1fcbdc57f261286f6a6c586de5ac9c47042` |
| `scripts/trial.sh` | `dd0512c2eb5cf3731e14f273cac68c6e60b9dc85469a113b78de837809107556` |
| `scripts/probe_recovery.sh` | `c600f8a07f13d85deeec83fac40d0004e4847d82ac4679824115add776d8b73e` |
| `Makefile` | `8d52e8cb32ddf3cd70de16ece180231260159f2c710ee724b0a7bab994cdefd3` |
| `.gitignore` | `c74a8fbe1077a6fde4991d57d543e67fb50d61303da9b59e49ca5debe0a60bf2` |
| `trials/phase0/tarball.tar.gz` | `33437e9d554faba57b288fc89f5b102d830f87e16b122b678a178a5bf1f9c271` (3691 B) |
| `trials/phase0/PROMPT.txt` | `75e82a5c889ac3e0b6dd4762fbe54bf298ebfa80d89586a8796feea929bee6ae` |
| `trials/phase0/transcript.jsonl` | `2e0a3203c65cbcedefc3b9297a172ad832adb6741346a369ea5bce9a2e6d14da` |
| `trials/phase0/controlled-env.json` | `498b0de78fa199217d113f4a62d2efcfd092f755c3d22907700a2c912e803cdf` |
| `trials/phase0/stalls.json` | `c207902e0f0fde1439098f1fb782cd756e0c0e996258615dd0fb476c94794db8` |
| `trials/phase0/leak-audit.json` | `738f5d554f927a89adaafb3bb817d415301391cc4eff789f0d5c300b54967950` |
| `trials/phase0/manifest.sha256` | `06ca3b2f44f1f266d1948753526911a14c1a1faa4da1255a0a5b4f81a126ef4f` |

Archive files verify from inside `trials/arms/current`; `unity/environment.md` is `34964f85917152f2931366b8d942c2f2866af8c065dc7ce50952eed64ce0143d`. The original docs remain in place and match the archive.

## Phase 0.5 results

Project: `/tmp/opencode/exit6-probe`, Editor 6000.6.12f1, Pipeline 1.0.1 installed at create, `--no-cloud`, 1,278,209,061 bytes, 500 package-lock lines, `packages-lock.json` sha256 `db33b12059ac0341b73281dfd888e8e8275148134c753e3e74507dde9c744058`.

| Step | Result | Time |
|---|---|---:|
| `unity projects create ... --no-cloud` | exit 0 | 135 s |
| `unity open ... --batchmode --until-ready` | exit 0, ready | 98 s |
| `unity test <project> --mode EditMode` while Editor PID 294358 open | **exit 6**, `COMMAND_FAILED`: project already open in Editor | 1 s |
| `unity close` | exit 0, graceful | 14 s |
| `unity build --target StandaloneLinux64` | exit 0, output 104,082,898 B, binary sha256 `acca1b8568202670d3dba8f06c2fc82be8e7d33b9674655ab3d6fbb4dd0eae59` | 153 s |

Total disposable-project time was about 401 s, inside the 30-minute box. Build log had only benign shutdown lines (`Curl error 42` on abort and `debugger-agent: Unable to listen on 36`); hard build errors were zero. Evidence is in `artifacts/phase0.5/linux64.json`, `artifacts/phase0.5/exit6.json`, and `artifacts/phase0.5/phase0.5.json` (ignored by git).

Cleanup: `unity projects remove` exit 0; project directory and 100 MB build output deleted; `unity status` exits 12 with no instances; no Unity process remained. The v9 split-verify assumption now has evidence: `unity test` on the same project while an Editor holds it open returns exit 6, so verify must close the Editor or use an isolated copy before testing.

## Acceptance tests

| # | Test | Result |
|---:|---|---|
| 1 | BUDGET sums | **PASS**: with 450/3000/3450, 4050, 4550; without 0/100/3000/3100, 3700, 4200; policy is the always-loaded prose after D3. |
| 2 | Hash files + archive manifest | **PASS**: `sha256sum -c` for BUDGET, prune-rule, and `cd trials/arms/current && sha256sum -c MANIFEST.sha256`. |
| 3 | Strict preflight | **PASS with invocation note**: direct `scripts/preflight.sh --phase 1` exits 1 on stale auth; `make doctor PHASE=1` exits 2 (make wraps the 1). Missing pinned Editor and `DISPLAY=:99` copies each exit 1. Literal `make doctor --phase 1` is rejected by GNU make itself (exit 2, unknown option) before the recipe; use `PHASE=1` or `make doctor-phase1`. |
| 4 | Doctor clean tree | **PASS**: `make doctor` exit 0, `git status --porcelain` empty. |
| 5 | Tarball exclusions/PII | **PASS**: 10 entries; no `docs/`, `artifacts/`, `trials/`, `refs/`, `.git`; no PII in names or extracted contents; `specs/pilot0.json` included. |
| 6 | Trial dry-run outputs | **PASS**: tarball, prompt, transcript, stalls, leak audit, controlled-env JSON, manifest; manifest verifies; leak audit `pass`; no agent launched. |
| 7 | Phase 0.5 exit 6 + Linux64 | **PASS**: exit 6 with `COMMAND_FAILED`; build exit 0, binary hash recorded. |
| 8 | versions.env | **PASS**: 4 lines, CLI/Editor/target match, packages lock pinned to the Phase 0.5 hash. |

## Trial harness detail

- Revision pinned to `2912a8e817715e3257f861a65f4ca85b97716d7d`; tarball has 10 entries: `UNITY.md`, four `unity/*.md`, `unity/versions.env`, `specs/pilot0.json`, and directories.
- Makefile is intentionally omitted: its targets depend on harness scripts excluded from the agent surface, and Pilot 0 needs only the docs + spec.
- Controlled env: `env -i` with HOME/PATH/DISPLAY/XAUTHORITY/XDG_RUNTIME_DIR/DBUS_SESSION_BUS_ADDRESS/TMPDIR/LANG; fresh HOME seeded with accounts.db, editor target/install config, keyrings, and Unity terms; no global skills, OptMem, or parent-session variables.
- Checkout: the agent executes inside the extracted pinned tarball (`extract/repo`), not the host repo; `pwd` in the `--agent` smoke test confirmed only UNITY.md, specs, and unity are visible.
- Network isolation: `unshare -Urn` with loopback up (`unshare-net-loopback`). Inside it, `unity --version` exits 0 and `unity auth status` exits 0 with `loggedIn=true`, `sessionState=stale`.
- `--agent 'echo agent-ok'` smoke test exited 0 and produced stdout/agent_end transcript events; the final run is the dry-run, so no real pilot was launched.
- Leak audit rejects forbidden prefixes and content matching account/PII patterns; tarball and extract are clean. The literal audit pattern lives only in `scripts/trial.sh`, which is not in the tarball.

## Deviations, limitations, and notes

1. **Literal `make doctor --phase 1` is not valid GNU make syntax.** Options beginning with `--` are parsed by make before the Makefile. Supported equivalents are `make doctor PHASE=1`, `make doctor-phase1`, or `bash scripts/preflight.sh --phase 1`.
2. **Stale auth is the one failing strict gate.** `unity auth login` opens a browser and was not run; re-authentication is a Phase 1 entry condition.
3. **Linux64 launch was not tested.** Phase 0.5 scope was one build; the binary and provenance are recorded, but 60 s launch/frame/p95 evidence remains for Phase 1/2.
4. **Phase 1 recovery probes are implemented but not executed.** Preflight is not green and there is no scaffold, so status is `deferred`, `contract_trigger=false`, and five probes are skipped with planned commands.
5. **Exit 6 is a real lockout, not a test failure.** The open-Editor test confirms the CLI returns `COMMAND_FAILED`; verify must close or isolate the Editor first.
6. **Artifacts are ignored.** `artifacts/phase0.5/*.json` and trial outputs remain on disk but are not committed, which is required for a clean doctor tree. This report stays tracked because it was already tracked.
7. **The trial tarball content is pinned to the code commit, not this report commit.** Re-running `make trial` repoints to HEAD; the recorded hash is the dry-run against the Phase 0.1 code commit.

## Phase 1 entry conditions

1. **Re-auth** with `unity auth login` so `sessionState` is not `stale`; `make doctor PHASE=1` must exit 0 with a clean tree.
2. **Start Pilot 0** with the pinned tarball and dry-run harness (`scripts/trial.sh --agent <agent>`), then collect the real transcript/stall file and run the leak audit.
3. **Keep the repo free of a project/scaffold.** Pilot 0 uses the current docs + `specs/pilot0.json`; scaffold arrives in Phase 2.
4. **Do not run `unity test` on a project that the same Editor holds open.** Close it first or use an isolated copy; exit 6 is proven.
5. **Before release acceptance:** run a StandaloneLinux64 launch smoke test (60 s/frames) and capture p95; the build-only result is not runtime proof.
6. **Real Phase 1 probes:** fence, exit 8/15/18, and Safe Mode only after preflight green + scaffold; `contract_trigger` stays false until then.

Remaining blockers: stale auth; literal make-option mismatch; Linux64 runtime launch evidence; real Phase 1 probe execution.
