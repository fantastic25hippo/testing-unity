# Phase 0 report

Status: **GREEN**
Date: 2026-12-09
Repo: `/home/sahil/Desktop/games/AI(games)/testing-unity`
Initial commit: `840e3f3871bc3c233f71be774c6a19f3978bc87c` - "Phase 0: contract, hashes, archive, spike" (tree `45d76e454f408dc67d646c95e57b8cab263bdb19`).
Follow-up commit: adds this report, the refreshed `doctor.json`, `trials/phase0/PROMPT.txt`, and a preflight warning wording fix. Identify it with `git log -1 --format=%H -- artifacts/phase0/report.md`.

Status rationale: every Phase 0 deliverable exists and is hashed; `make doctor` exits 0; both recovery probes ran; the spike has 10 passes and one permitted deferral (exit 6). No project, scaffold, build, GUI, cloud project mutation, MCP call, secret, or destructive action was performed; auth/license/org checks were read-only. The old docs are untouched and archived.

## Deliverables and SHA256

Hashes below are of the files as committed by the follow-up commit unless noted.

| Path | SHA256 | Notes |
|---|---|---|
| `docs/prune-rule.md` | `f9fdd9875a86f2cdd865dcfc015d32d66a07b6977be8d03bc89ddbdd4690ba45` | H123 + D3 semantics; 2264 B |
| `docs/prune-rule.sha256` | `bb851328fab31bd9c5aea0c2eb2046c6f77034e5c0697e67711ece0054ccccb7` | contains `f9fdd9...ba45` |
| `docs/BUDGET` | `e2dd01608ff1a866a3b1df141b9c41f9b52a38b006262a3d8f3567b3d2ecbeec` | caps + both total rows; 1020 B |
| `docs/BUDGET.sha256` | `3615c1c17369e4e9ba15983981f45b038d2a4288a364ae2dec3161718c672024` | contains `e2dd01...beec` |
| `trials/arms/current/MANIFEST.sha256` | `cd8cf341c59c4411d945eaecb541b6832a65f96955e805bb89595332605c501e` | hashes all 5 archived docs |
| `trials/arms/current/UNITY.md` | `85a43eed1138a45b6a90cde49ee656140450aff4113a664848a40dade7558acd` | byte-identical to original |
| `trials/arms/current/unity/agent-usage.md` | `b2c094a19ef19918d82df60cf89b019cdb6a8b5481ec495de8ed6cf17d571f82` | byte-identical to original |
| `trials/arms/current/unity/commands.md` | `9cd0cd416125a163f0573ee5ef1fccb29e7defb9fc9760603016b10ded6c7c27` | byte-identical to original |
| `trials/arms/current/unity/environment.md` | `40734dbe2fd604dfa77090dc0f3a8cd337596b7e54a2fceb1e7e4f0be04c2424` | byte-identical to original |
| `trials/arms/current/unity/reference-links.md` | `411c74103512a8498fb2613017781cb8d968029a9445917581bf035e50a75182` | byte-identical to original |
| `Makefile` | `86e5e081dbb58a82adff1fc02331aea792376258bdce2e1c67ea77c9bd2cd4ae` | `help`, `doctor`, `trial` |
| `.gitignore` | `97e411e7c5042b5b4dc2497a1980b5253cd4f20694bd0e67d50069c3b629a86b` | 4 required entries |
| `scripts/preflight.sh` | `22048f1ca2e87f6b1626c204eb77f0f3e998ae99a6b74a2dd0ac682d9c0d84b3` | 30 s per CLI call; 3 min timebox |
| `scripts/trial.sh` | `f984d5425f4c723994bb2100a3a4992e194a34e3f51b14ae8dbae54d45f7c39e` | pinned archive; no agent launch |
| `scripts/probe_recovery.sh` | `d3941026483da93fb1c433a0132a112535434c06fc0435ba2ae746854ce84640` | phase 0 probes; always exit 0 |
| `artifacts/phase0/doctor.json` | `d79e4ce886cf708a00231d37276e3e0b6e02a5022f32ed125f621e020382e6df` | post-commit snapshot: HEAD H1, dirty 3, doctor OK |
| `artifacts/phase0/recovery.json` | `d4c8fb48ea7ac02713dde30d7598766cc42e52f2fd01a3f9f947aca263be7978` | both probes informational |
| `artifacts/phase0/spike.json` | `da56fb39dacc9e524362afa09141f0f673df78323b3825b46f7b2c5fa8425fa3` | 10 pass, 1 deferred |
| `trials/phase0/PROMPT.txt` | `e25991622d5d8cd298df180514b0abf1987735bfa6186113acdacceadd0e891b` | neutral prompt |
| `trials/phase0/tarball.tar.gz` | `a8bb599b3a2dacffd4ac9ae02e8b8c1f80980bad766e5594f65bb3519ee28181` | 13481 B; pinned to H1; gitignored |

`sha256sum -c docs/prune-rule.sha256`, `sha256sum -c docs/BUDGET.sha256`, and `sha256sum -c trials/arms/current/MANIFEST.sha256` all passed. The original `UNITY.md` and `unity/*.md` hashes match the archive manifest exactly.

## Commands and exit codes

### Spike and recovery probes

| Command | Exit | Result |
|---|---:|---|
| `unity --version` | 0 | `1.3.0` |
| `unity auth status --format json` | 0 | logged in; `sessionState=stale`; oauth/keyring |
| `unity editors --format json` | 0 | 5 known versions; pinned `6000.6.12f1` present with a binary location |
| `printenv DISPLAY` | 0 | `:0` |
| `test -d <Editor>/Data/PlaybackEngines/LinuxStandaloneSupport` | 0 | present |
| `xdpyinfo -display :0` | 0 | X.Org 21.1.11; display usable |
| `unity doctor --format json` | 0 | 5 checks pass, `fex-emu=info` |
| `unity license status --format json` | 0 | active; Unity Personal + Asset Store assigned |
| `unity license --help` | 0 | `status`, `activate`, `return`, `server` listed; fallback not needed |
| `unity build --list-targets --format json` | 0 | 23 targets; `StandaloneLinux64` is zero-code; works without a project |
| `unity modules 6000.6.12f1 --format json` | 0 | 17 modules; `linux-il2cpp` and `linux-server` not installed |
| `unity preflight --format json` | 0 | supplemental: license active, terms accepted, 1 installed Editor |
| `unity command --format json` (no Editor) | **12** | expected `EDITOR_NOT_RUNNING`; informational |
| `unity status --project-path /tmp/opencode/nonexistent --format json` | **12** | `STATUS_NO_INSTANCES`; informational |
| exit-6 trigger | not run | deferred to Phase 1: needs a project + open Editor |

Per-command durations were 2-2622 ms; the whole spike took about 10 s of command time, well inside the 10-minute box. Raw outputs were captured in `/tmp/opencode/spike-raw` (transient, not committed).

### Phase 0 harness runs

| Command | Exit | Result |
|---|---:|---|
| `make help` | 0 | 3 targets listed |
| `bash -n` on `scripts/preflight.sh`, `scripts/trial.sh`, `scripts/probe_recovery.sh` (3 runs) | 0 | syntax ok in all three |
| `make doctor` (pre-commit) | 0 | OK; auth stale + dirty tree warnings |
| `bash scripts/probe_recovery.sh --phase 0` | 0 | `recovery.json` written; probes 12/12 |
| `bash scripts/trial.sh` (pre-commit) | **1** | expected: "no HEAD commit"; no partial output |
| `git commit -m "Phase 0: contract, hashes, archive, spike"` | 0 | H1 `840e3f3...`; 23 files |
| `make trial` (post-commit) | 0 | tarball pinned to H1; prompt written |
| `make doctor` (post-commit H1; run twice, warning wording fixed between runs) | 0 | OK; HEAD H1, dirty 3 (generated/updated files) |
| `sha256sum -c docs/prune-rule.sha256`, `-c docs/BUDGET.sha256`, `-c trials/arms/current/MANIFEST.sha256` | 0 | all OK |

## Spike results

- CLI/auth/license/display: all healthy. The only non-green signal is `sessionState=stale`; no re-auth was attempted because that could prompt.
- License: `active=true`; Unity Personal and Asset Store assigned; Editor 6000.6.12f1 terms accepted.
- Display: `DISPLAY=:0`, X socket present, `xdpyinfo` succeeds. No GUI was opened.
- Editors: `unity editors` lists 5 known versions but only `6000.6.12f1` has a location; `unity preflight`/`doctor` report one installed Editor. The pinned entry and binary exist.
- Linux64: `StandaloneLinux64` is a zero-code target and `PlaybackEngines/LinuxStandaloneSupport` exists. `linux-il2cpp` and `linux-server` are not installed, so the Mono Linux target is the expected path; this remains unproven until a real build in Phase 1/2.
- Exit 6: not proven. `unity --help` defines it as `COMMAND_FAILED` (generic). No non-destructive trigger exists without a project; no project was created.

## Probe results

- (a) `unity command --format json` with no Editor: exit 12, `EDITOR_NOT_RUNNING`. Expected, informational.
- (b) `unity status --project-path /tmp/opencode/nonexistent --format json`: exit 12, `STATUS_NO_INSTANCES`. Recorded, no expected value. With no Editor running, an existing and a nonexistent path return the same code, so the wrong-path distinction is deferred to Phase 1.
- Both are stored with `status: informational` in `artifacts/phase0/recovery.json`; the script exits 0.

## Deviations, limitations, and notes

1. **Two commits.** H1 is the required initial commit and contains every deliverable except this report. A report cannot contain the hash of the commit that contains it, and the trial tarball can only be pinned after a commit, so a follow-up commit adds this report, `PROMPT.txt`, the post-commit `doctor.json`, and a preflight warning wording fix. H1 content is otherwise final.
2. **Doctor snapshot is pre-commit of the follow-up commit.** It records HEAD H1, branch `main`, and 3 dirty entries (`trials/phase0/`, `doctor.json`, `preflight.sh`). That is the honest state at capture time; the final tree is clean after the follow-up commit (tarball is ignored).
3. **`unity editors` count is not install proof.** It lists 5 versions, 1 installed. `doctor.json` therefore checks the pinned location, not just `total > 0`.
4. **Auth email omitted.** `auth status` exposes an email; artifacts record only `loggedIn`, `sessionState`, `mode`, and `credentialSource` to avoid copying personal data.
5. **Trial harness is Phase 0-minimal.** It pins HEAD and writes a neutral prompt; it does not yet provide the controlled `env -i`, fresh HOME, transcript, stall log, or leak audit required in Phase 1.
6. **No scaffold, project, build, GUI, cloud project mutation, MCP call, or secret.** `trials/arms/current/` is a byte-identical copy; the old docs remain in place.
7. **Exit 6 and the phase-1 recovery probes are unproven.** Both were explicitly deferred by the Phase 0 instructions.

## Phase 1 readiness

GREEN for starting Pilot 0, with three watch items:

1. **Stale auth session.** The CLI reports `loggedIn=true` but `sessionState=stale`. An isolated `env -i` run with a fresh HOME may hit a sign-in or license prompt, which violates the contract. Pre-warm/re-auth and verify inside the controlled env before the pilot; treat any prompt as a blocked run.
2. **Linux64 build is unproven.** The Mono playback engine directory exists and `StandaloneLinux64` is listed, but no project build has run and `linux-il2cpp`/`linux-server` are absent. Validate one real StandaloneLinux64 build early in Phase 1/2 and record its p95/launch evidence; do not rely on the `unity editors` module field.
3. **Trial isolation and exit-6 evidence are incomplete by design.** Phase 1 must extend `scripts/trial.sh` with the controlled environment, transcript, stall log, and leak audit, and must earn the exit-6/fence/8/15/18 probes with a project + open Editor. Until then, Phase 0 proves the contract surface only.

Positive readiness: `make doctor` exits 0; the pinned Editor and display work; 241 GiB free (>=80 GiB); one tarball at H1 reproduces the current docs; the archive/hash chain verifies.
