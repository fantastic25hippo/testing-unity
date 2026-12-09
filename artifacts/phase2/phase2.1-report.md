# Phase 2.1 report — zero-gameplay scaffold (fresh rebuild)

Date: 2026-12-10 (UTC). Implementer: this thread only (no subagent, no sibling worktree).
Starting point: `1873b39` (restart baseline), tagged `pre-phase2` at `07617cd`.
This commit is the report gate for Phase 2.1; it is **not** reviewed or accepted yet.

## What was built

Fresh project created from the installed Unity 6000.6.12f1 Universal 2D template
(`unity projects create scaffold --template com.unity.template.universal-2d --no-cloud`),
then trimmed. No code from `/tmp/opencode/phase2-*` was read or copied; only the
hashes were recorded in `restart-baseline.md`.

- `scaffold/` — 65 source files, 440 KB, no `Library/`, `Builds/`, `Logs/`, `UserSettings/`.
- `scaffold/Assets/Scenes/Main.unity` — exactly 4 root GameObjects:
  `Main Camera` (orthographic, tag MainCamera, URP additional data),
  `Global Light 2D` (Light2D global), `GameRoot`, `RunProbe`.
- `scaffold/Assets/Scripts/GameRoot.cs` — state seam: `Title/Playing/Won/Lost`,
  hearts, cells, hazards, player/cell/hazard positions, `StartRun`, `RestartRun`,
  `StateChanged`, `PlayEntryCount`, `RunSerial`; test hooks under `#if UNITY_EDITOR`
  (`TestConfigureRun`, `TestSetPlayerPosition`), so they never enter player builds.
- `scaffold/Assets/Scripts/RunProbe.cs` — JSON with `run_id`, `nonce`, `frames`,
  `play_frames`, `play_seconds`, `p50/p95/p99/mean/max` ms, `state_transitions`,
  `play_entries`, `resolution.width/height/mode`, `editor`, `batch_mode`, scene,
  product, Unity version. Args: `-probe-out`, `-probe-run-id`, `-probe-nonce`,
  `-probe-autostart`; env fallbacks. Atomic write (tmp + rename), 1 s cadence in a
  player, 5 s in the Editor, final write on disable/quit.
- `scaffold/Assets/Editor/AgentCommands.cs` — `[CliCommand("agent","selfcheck",...)]`,
  read-only; returns project/scene/input/build/packages JSON and exits non-zero when
  the scaffold is not intact.
- Tests: `Assets/Tests/EditMode/ConfigTests.cs` (C1–C5) and
  `Assets/Tests/PlayMode/AcceptanceTests.cs` (AC1–AC7, `InputTestFixture`,
  `[UnityTest]`). AC3–AC6 are the gameplay contract and intentionally red on the
  empty scaffold.
- `make new SLUG=` + `scripts/new_game.sh` — validates slug/spec JSON, copies
  scaffold + `specs/<slug>.json` to `games/<slug>/spec.json`, rewrites
  `productName`, refuses to overwrite, excludes `Library/Builds/Logs/UserSettings`
  and IDE project files.
- `unity/versions.env` — `PACKAGES_LOCK` regenerated from `db33b120…` to
  `31f4cd39…` (scaffold `packages-lock.json`, 470 lines), per the Phase 0 carry-forward.
- `.gitignore` — `UserSettings/`, `*.csproj`, `*.sln`.

## Package set (trimmed from the template)

`com.unity.render-pipelines.universal 17.6.0`, `com.unity.inputsystem 1.20.1`,
`com.unity.test-framework 1.8.0`, `com.unity.pipeline 1.0.1`,
`com.unity.2d.common 15.0.0` (kept for URP 2D Light2D support),
`com.unity.ugui 2.6.0`, plus built-in modules. Removed: 2D animation/Aseprite/PSD/
Sprite/Tilemap/SpriteShape/tooling, collab-proxy, Rider/Visual Studio, Learn IET,
Timeline, Visual Scripting, and their template Welcome/scene-template assets.

## Verification (commands and results)

| Check | Command | Result | Evidence |
|---|---|---|---|
| Compile | Editor import + `unity recompile scaffold` | completed, 0 errors, 0 warnings | console ground truth below |
| Console | `unity command console status` | `consoleErrors 0`, `consoleWarnings 0`, `compilationFailed false`, `compiling false` | `artifacts/phase2/console-status.json` |
| Selfcheck | `unity command agent selfcheck` | exit 0, `ok true`: 1 GameRoot, 1 RunProbe, 1 camera, 1 Light2D, scene loaded, input handler 1, Linux64 active | `artifacts/phase2/selfcheck.json` |
| EditMode | `unity test scaffold --mode EditMode -o artifacts/phase2/editmode.xml` | Passed 5/5 | `artifacts/phase2/editmode.xml` |
| PlayMode | `unity test scaffold --mode PlayMode -o artifacts/phase2/playmode.xml` | 7 tests, 3 passed, 4 failed (AC3–AC6) — expected | `artifacts/phase2/playmode.xml` |
| `make new` | `make new SLUG=testgame` then removed | 66 files in game, no Library/Builds, AC hash match, spec copied, productName rewritten | `artifacts/phase2/makenew.txt` |
| Hashes | `make check-hashes` | all OK | command output |

Selfcheck JSON: `ok true`, `product Scaffold`, `company TestingUnity`,
`unity_version 6000.6.12f1`, `active Assets/Scenes/Main.unity`, `run_state Title`,
`handler 1`, `package 1.20.1`, `active_target StandaloneLinux64`, `main_scene_enabled true`.

PlayMode per-test: AC1 `Passed`, AC2 `Passed`, AC3 `Failed` ("pressing rightArrow did
not move the player"), AC4 `Failed` ("hazard contact must cost at least one heart"),
AC5 `Failed` (expected 0 hearts), AC6 `Failed` (expected 0 cells), AC7 `Passed`.
This is the intended empty-scaffold state: `make verify` must fail at AC3–AC6 until
Phase 3 gameplay exists.

Key hashes:
```
AcceptanceTests.cs           c0ad7161b775dc10dfb634a15c1ebb887c17fe43a20c29ce86e1e5556ea30bde
Assets/Scenes/Main.unity     897e1a41993507891eae34c9af3a3c9cbb82ed31a6d1bce148f32e7980216c33
Packages/manifest.json       237e929380aa5922bc9554c354f8d7b65671408539b9e05e4a0deec1ebeb657b
Packages/packages-lock.json  31f4cd398a947e7d7045f98b5e30a1183beabe99826e8458372aebc6393603b3
```

## Deviations and limits

1. Stage 0 text said "5 allowed objects"; the plan lists four (camera, 2D light,
   GameRoot, RunProbe). The scene enforces exactly four. The "5" was a wording error.
2. This is 2.1 only. No build, no player smoke, no p95 threshold, no checkers,
   no `make verify`, no fault 8/8 (all 2.2). No gameplay (no player, cells,
   hazards, UI, win/lose).
3. PlayMode red is deliberate and named; it is not a green verification claim.
4. CLI auth session is `stale`; license is active and no auth was needed here.
   Phase 1 strict preflight would fail until re-auth.
5. The template's project-wide Input Actions asset was deleted with the template
   extras; the dangling `EditorBuildSettings.m_configObjects` reference was cleared.
6. `Library/` was removed after verification to keep the scaffold source-only;
   it regenerates on the next open.

## Rollback

```bash
# stop all agents and Unity processes first
git reset --hard pre-phase2        # or 07617cd
rm -rf scaffold/ games/ Library/ Builds/ artifacts/phase2/
git tag -d pre-phase2              # optional
```

This deletes the scaffold, `make new`, the regenerated lock pin, this report and the
ignored Phase 2 evidence. No remote push was made.

## Gate

Five independent reviewers must review this frozen commit and return
ACCEPT | CHANGES | BLOCK with exact paths. No Phase 3 work starts before that.
