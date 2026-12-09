# Phase 0.2 report

Status: **CONDITIONAL**
Date: 2026-12-09
Repo: `/home/sahil/Desktop/games/AI(games)/testing-unity`

- Phase 0.2 code commit: `e9252c334ecdea16a2ebbff153484c6169399d01` — "Phase 0.2: review fixes" (tree `7e87be7a43b7c9776086215dd3960c31c6dc8cc3`).
- This report is added by a follow-up commit; identify it with `git log -1 --format=%H -- artifacts/phase0/report.md`.
- Trial tarball is pinned to the Phase 0.2 code commit; the report commit is not in the tarball.
- Disposable project and source build directory are removed. Build tree, log, provenance, and launch log are preserved under `artifacts/phase0.5/`.

Status is CONDITIONAL because a real model agent, Phase 1 probe execution, and Linux64 frame/p95 proof remain. Auth was refreshed successfully; it is not a current blocker.

## Applied fixes

- **Budget:** without_AGENTS is `always=100` (policy.json), `per_task=3000`, `total=3100`, `contract=3700`, `overflow=4200`; with_AGENTS unchanged.
- **Skills/PII:** the `Skills installed` line and `~/.grok` path are removed from `unity/environment.md` and the archive; the docs-only trial contains no installed-skills or account PII.
- **Trial scope:** docs-only — `UNITY.md`, `unity/*.md`, `specs/pilot0.json`; no `Makefile`, `scripts/`, `docs/`, `artifacts/`, `trials/`, `refs/`, `.git`, or `unity/versions.env`. Prompt says there is no `make verify` yet.
- **Pin/overwrite:** trial requires an explicit `--rev`; `make trial-pinned`; existing hash-named tarballs are refused (verified exit 3).
- **Stalls:** streaming `transcript.jsonl` with timestamps; `output-gap` (default 120 s, configurable), nonzero `exit-code`, and repeated-output/`repeat-command` detectors; stall IDs such as `STALL-1` feed H123.
- **Network/model path:** `--network=model` default; the agent runs against the extracted docs-only checkout with remote-model egress allowed, while Unity CLI probes run in an `unshare` loopback netns. No network-off claim is made.
- **Preflight:** `make doctor PHASE=1` and `make doctor-phase1` write `artifacts/phase1/doctor.json`; Pipeline fails only on a non-loopback Pipeline port, while non-Pipeline listeners and unverified inventory are warnings.
- **Auth:** `unity auth login --non-interactive` exited 0 and changed sessionState from `stale` to `fresh`. Strict preflight now exits 0 on a clean tree.
- **Linux64:** rebuild preserved the output tree; launch recorded; fields below match log/tree.

## Key hashes

| Artifact | SHA256 |
|---|---|
| `docs/BUDGET` | `d3f465763de8894c156691cdf46bc26057ad5f33a49c410a7e74a782821174b8` |
| `docs/prune-rule.md` | `639e9db9423955b13af98caf2c8181081e2d55413387fdcda75423256c7c93b8` |
| `trials/arms/current/MANIFEST.sha256` | `3564eb300804742a1c9ca8809426cae60aeb964c54832387458840f58cc80cf2` |
| `unity/environment.md` | `50f729df5780b8d7e7c3935816655363cb2a1618c4f0f730613e1cb6df2e6e0b` |
| `unity/versions.env` | `718872c1e0915054c83837e98ae9081e3d6bb3fb903b0c18bafe500ec7e498e0` |
| `specs/pilot0.json` | `afbd671d9718b1a86373893261a2a2a535ce2dda69e620f24d3a7fc6114c03fa` |
| `scripts/preflight.sh` | `9d445cc82f27035a22837fd5ca3fc8fa1712aa9bebdac977540a5075428feeb3` |
| `scripts/trial.sh` | `de6fb94c791542718cfdc147ba3bfdf3c98cdaa1b00aafe91ee404578ed91284` |
| `scripts/stream_runner.py` | `17077d6e9be403a6a4f19b15e6d814d852bcc062a91db8a059554743a1b1faa5` |
| `scripts/probe_recovery.sh` | `c600f8a07f13d85deeec83fac40d0004e4847d82ac4679824115add776d8b73e` |
| `Makefile` | `fa928669a1802eca091cffff2a37e6070b6ac90f10d931bbf0a0a80e4651ffa8` |
| `.gitignore` | `9ffd343c26b84c702644c44e9fa238628d33c5b848a2b5f695503a5732d7b71b` |
| `trials/phase0/tarball.tar.gz` | `bbaf4e99b9527ca102018f9544e37cb1626315c2e809239f239708a6368be45e` (3464 B) |
| `trials/phase0/PROMPT.txt` | `f9b2bcd707a6b5407cd023ba549ac868ae0aaaa929b157345a8c98fd94b5802a` |
| `trials/phase0/transcript.jsonl` | `ab3593281e1c3a56f992023d4267b3bf1043064b47f239e62f775a08a32f9db5` |
| `trials/phase0/stalls.json` | `5764c2bc11b2385c238544f8ebb6f45110b9cfe10f175b1c1b77223e28e1464a` |
| `trials/phase0/leak-audit.json` | `1b505af8329316b78b86e7fff6fa02ec76bebfdb24e47518c26566fea0eef0e0` |
| `trials/phase0/controlled-env.json` | `66f18faaac7cc4daac3a8186ab7a396b4e49b70c007010283721f12f859ed45a` |
| `trials/phase0/manifest.json` | `053892ae417f2b4fc0fa7a3e6988f40404a9b092bda194654a93def9c1c9a347` |
| `trials/phase0/manifest.sha256` | `1592ee8e5e7dc963a7d05dc02b203b5990373a62ac33cd9fb57b23205f18418e` |
| `trials/phase0/stall-test/stalls.json` | `450d7c4fd8cc8752f33fabf6b6dfdcb91f3c660e2be7698a8ccb74d743fcc428` |
| `artifacts/phase0.5/linux64.json` | `9fbfa2e7421e6d15147c84bc57c23b1ccddc9195b35846b1b0a8d911f7038843` |

The archive manifest verifies from inside `trials/arms/current`. `docs/BUDGET.sha256` contains `d3f465...` and `docs/prune-rule.sha256` contains `639e9d...`. `make check-hashes` exits 0.

## Linux64 evidence (required fields)

| Field | Value |
|---|---|
| `cli_return_ms` | 161000 |
| `build_log_duration_ms` | 114799 (last `##utp` duration in `build.log`) |
| `provenance_duration_ms` | 159596 |
| `wall_seconds` | 161 |
| `executable_bytes` | 4824 |
| `output_tree_bytes` | 104082898 |
| `output_tree` | `artifacts/phase0.5/build-tree` (100 MB) |
| `executable` | `artifacts/phase0.5/build-tree/exit6.x86_64` |
| `binary_sha256` | `acca1b8568202670d3dba8f06c2fc82be8e7d33b9674655ab3d6fbb4dd0eae59` |
| `file` | ELF 64-bit LSB executable, x86-64, dynamically linked, stripped |
| `ldd` | `UnityPlayer.so` resolves inside `build-tree`; libm, libgcc_s, libc, libanl, ld-linux present |
| `build_log` | `artifacts/phase0.5/build.log` (825555 B) |
| `provenance` | `artifacts/phase0.5/exit6.provenance.json` (outcome success, exit 0) |
| `launch.exit` | 124 (`xvfb-run -a timeout 10 ./exit6.x86_64 -batchmode -logFile launch.log`) |
| `launch.wall_ms` | 12157 |
| `launch.crash` | false |
| `launch.renderer` | llvmpipe (LLVM 20.1.2) / Mesa 25.2.8, OpenGL 4.5 Core |
| `launch.frame_advance` | not proven (batch mode; no RunProbe frame counter) |
| `launch.log` | `artifacts/phase0.5/launch.log` |

The source project and source build directory were deleted; the output tree, build log, provenance, and launch log were copied first. `artifacts.json`, `phase0.5.json`, `linux64.json`, and `exit6.json` all carry the same cleanup object (`status=pass`, registry remove exit 0, project/source build removed, build tree preserved, no Editor process). `unity build` is asynchronous; Phase 2 verify must wait for `Build Finished, Result: Success` plus provenance, not the CLI return alone.

## Trial evidence

- Docs-only tarball has 9 entries: `UNITY.md`, four `unity/*.md`, `specs/pilot0.json`, and directories. No `Makefile`, `scripts/`, `docs/`, `artifacts/`, `trials/`, `refs/`, `.git`, or `unity/versions.env`.
- Revision pinned: `e9252c334ecdea16a2ebbff153484c6169399d01`; `manifest.json` says `mode=docs-only`; the prompt says no `make verify` yet.
- Re-running the same pin is refused with exit 3 (evidence: `artifacts/phase0.2/refuse-overwrite.txt`); the existing hash-named tarball is not overwritten.
- Leak audit `pass`: no PII, installed-skills line, `~/.grok`, `OpenCode`, or planning paths; `specs/pilot0.json` present.
- Controlled env: fresh HOME seeded with accounts.db, editor target/install config, keyrings, and Unity terms; `env -i` allows only HOME/PATH/DISPLAY/XAUTHORITY/XDG_RUNTIME_DIR/DBUS_SESSION_BUS_ADDRESS/TMPDIR/LANG. Auth probe exits 0 with sessionState `fresh`.
- Network: `--network=model` default. Agent runs in the extracted checkout with remote-model egress allowed; probes run in `unshare-net-loopback`. `controlled-env.json` records `network_mode`, `agent_network`, `probe_network`, and the model path; it does not claim network-off.
- Smoke: `--agent 'unity --version'` exits 0 inside the controlled env, with stdout `1.3.0` and `agent_start`/`agent_end` events.
- Stall test: `--agent 'sleep 5; echo done' --stall-gap 2` produced `STALL-1` (`output-gap`, 2.0 s) and a complete transcript (`agent_start`, `agent_stall`, `stdout=done`, `agent_end`). Evidence: `trials/phase0/stall-test/`.
- Exit-code and repeat-command detectors were separately exercised: `false` produced `STALL-1` (`exit-code`, exit 1), and three identical `x` lines produced `STALL-1` (`repeat-command`, count 3). H123 can consume `stall_ids`.

## Auth and preflight

- Before login, strict preflight reported `auth_session_stale` (evidence: `artifacts/phase0.2/stale-fatal.txt`).
- `unity auth login --non-interactive --format json` exited 0 and left `sessionState=fresh`; no manual browser interaction was required. The artifact is sanitized at `artifacts/phase0.2/auth-login.json`.
- `make doctor PHASE=1` exits 0 on the clean tree and writes `artifacts/phase1/doctor.json`; only non-Pipeline loopback warnings remain. `make doctor` writes `artifacts/phase0/doctor.json` and leaves `git status --porcelain` empty.
- Literal `make doctor --phase 1` is still rejected by GNU make itself (unknown option) before the recipe; use `make doctor PHASE=1`, `make doctor-phase1`, or the direct preflight script.

## Acceptance tests

| # | Test | Result |
|---:|---|---|
| 1 | BUDGET sums/hashes; without always=100/total=3100 | **PASS**; `always=100`, total 3100, contract 3700, overflow 4200; hashes verify. |
| 2 | Linux64 JSON matches log/tree; log/provenance retained; launch recorded | **PASS**; 114799 log duration, 104082898 tree bytes, 4824 executable, exit 124 no crash. |
| 3 | Tarball docs-only; leak audit; PII/skills absent; `--rev` pinned; no planning paths | **PASS**; 9 entries, 3464 B, leak pass, revision H1, overwrite refused. |
| 4 | Stall detector nonempty stall + complete transcript | **PASS**; `STALL-1` output-gap, transcript complete; exit/repeat detectors also exercised. |
| 5 | `make doctor PHASE=1` writes `artifacts/phase1`; stale fatal; after re-auth exit 0 | **PASS**; stale fatal observed pre-login; after non-interactive re-auth exit 0 and phase1 file written. |
| 6 | Report CONDITIONAL; clean tree; hashes verify | **PASS**; `git status --porcelain` empty after doctor; hashes verify. |
| 7 | No Phase 1, scaffold, or repo project | **PASS**; no scaffold, no project in repo, disposable project removed. |

## Deviations, blockers, and residual risks

1. **Real model agent not run.** Only `unity --version` was executed through the agent path; the model endpoint itself is a Phase 1 entry condition.
2. **Phase 1 probes deferred.** Fence/exit 8/15/18/Safe Mode remain gated on preflight green + scaffold; `contract_trigger=false` in `artifacts/phase1/recovery.json`.
3. **Linux64 launch is no-crash, not frame-proof.** Exit 124 after 10 s under xvfb; frame advance and p95 remain unproven.
4. **Auth freshness is time-limited.** Keep the session fresh before the pilot; re-login is non-interactive but must be verified in the isolated HOME.
5. **Literal `make doctor --phase 1` is invalid GNU make syntax.** Supported forms are listed above.
6. **Packages lock can move after `make new`.** `versions.env` pins the Phase 0.5 value; Phase 2 must regenerate/compare after scaffold.

## v9 amendments to carry forward

- D3 metric: 100 B policy always / 3,100 per task / 3,700 contract / 4,200 overflow.
- `unity build` is asynchronous; `verify` waits for build finished + provenance.
- Pilot 0 is docs-only; `make verify` starts after scaffold.
- Model path is explicit; do not claim network-off for a remote-model agent.
- `versions.env` packages-lock may change after `make new`; Phase 2 regenerates/compares.

## Phase 1 entry conditions

1. Keep `unity auth status` fresh; re-run `unity auth login --non-interactive` before an isolated pilot.
2. `make doctor PHASE=1` exits 0 on a clean tree and writes `artifacts/phase1/doctor.json`.
3. Run a real model agent with `scripts/trial.sh --rev <pin> --out-dir ... --agent <cmd>` inside the docs-only checkout, then inspect transcript/stalls/leak audit.
4. Keep the repo free of a project/scaffold; Pilot 0 stays docs-only.
5. Do not run `unity test` while the same project is open in an Editor (exit 6); close or isolate first.
6. Before release acceptance, add Linux64 frame/p95 evidence on top of the recorded no-crash launch.
7. Execute the real Phase 1 fence/8/15/18/Safe Mode probes only after preflight green + scaffold.

Remaining blockers: real model-agent smoke; Phase 1 probe execution; Linux64 frame/p95 evidence; auth freshness maintenance.
