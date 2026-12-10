#!/usr/bin/env python3
"""Run the Phase 2.2 data-checker self-test matrix (no Unity).

Positive cases prove the checkers can pass a labelled synthetic fixture; negative
cases prove named gates reject zero tests, edited copies, missing target_platform,
spec divergence, short play, zero samples, empty/stale nonce, editor=true,
Editor-resolution/upscaled captures, p95 over threshold, non-zero exit codes,
out-of-window timestamps, short clips, artifact hash mismatch and AC trace
failure. Outputs land in `outputs/` (one file per case plus SUMMARY.txt).

The synthetic fixture is checker self-test data only, never acceptance evidence.

Usage:
  python3 artifacts/phase2.2/checkers/run_selftest.py
"""

from __future__ import annotations

import hashlib
import importlib.util
import json
import shutil
import subprocess
import sys
sys.dont_write_bytecode = True
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO_ROOT = HERE.parents[2]
SYNTHETIC = HERE / "synthetic"
TMP = Path("/tmp/opencode/phase2.2-checkers-selftest")
OUTPUTS = HERE / "outputs"
PYTHON = sys.executable

TRACE = REPO_ROOT / "scripts/check_trace.py"
SPEC = REPO_ROOT / "scripts/check_spec.py"
QUALITY = REPO_ROOT / "scripts/check_quality.py"
EVIDENCE = REPO_ROOT / "scripts/check_evidence.py"
FIXTURE_SPEC = REPO_ROOT / "specs/fixture.json"
QUALITY_TEMPLATE = REPO_ROOT / "unity/templates/quality.json"
SCAFFOLD = REPO_ROOT / "scaffold"
XML_21 = REPO_ROOT / "artifacts/phase2/playmode.xml"


def load_json(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def write_json(path: Path, document: dict) -> None:
    path.write_text(json.dumps(document, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def load_fixture_generator():
    spec = importlib.util.spec_from_file_location("synthetic_fixture", SYNTHETIC / "build_fixture.py")
    module = importlib.util.module_from_spec(spec)
    assert spec.loader is not None
    spec.loader.exec_module(module)
    return module


def run_case(name: str, command: list[str], expected_exit: int, gate: str | None = None) -> bool:
    process = subprocess.run(command, cwd=REPO_ROOT, capture_output=True, text=True, check=False)
    output = process.stdout + process.stderr
    ok = process.returncode == expected_exit and (gate is None or gate in output)
    lines = [
        f"$ {' '.join(str(part) for part in command)}",
        f"cwd: {REPO_ROOT}",
        output.rstrip(),
        "",
        f"exit={process.returncode} expected={expected_exit}",
        f"gate={gate or '-'} gate_present={gate is None or gate in output}",
        "RESULT: PASS" if ok else "RESULT: FAIL",
        "",
    ]
    (OUTPUTS / f"{name}.txt").write_text("\n".join(lines), encoding="utf-8")
    print(f"{'PASS' if ok else 'FAIL'} {name} (exit {process.returncode}, expected {expected_exit})")
    return ok


def copy_game(name: str) -> Path:
    destination = TMP / name
    shutil.copytree(TMP / "base", destination)
    return destination


def main() -> int:
    if OUTPUTS.exists():
        shutil.rmtree(OUTPUTS)
    OUTPUTS.mkdir(parents=True)
    if TMP.exists():
        shutil.rmtree(TMP)
    TMP.mkdir(parents=True)

    fixture = load_fixture_generator()
    fixture.build(TMP / "synthetic")
    shutil.copytree(TMP / "synthetic/game", TMP / "base")

    base = TMP / "base"
    play_xml = base / "evidence/tests/playmode.xml"
    cases: list[bool] = []

    # ---- check_trace -----------------------------------------------------
    cases.append(
        run_case(
            "check_trace-synthetic-pass",
            [PYTHON, str(TRACE), "--game", str(base), "--spec", str(FIXTURE_SPEC),
             "--xml", str(play_xml), "--scaffold", str(SCAFFOLD)],
            0,
        )
    )
    cases.append(
        run_case(
            "check_trace-2.1-xml-fail",
            [PYTHON, str(TRACE), "--game", str(base), "--spec", str(FIXTURE_SPEC),
             "--xml", str(XML_21), "--scaffold", str(SCAFFOLD)],
            1,
            "[ac-pass]",
        )
    )
    trace_edit = copy_game("trace-edited")
    edited = trace_edit / "Assets/Tests/PlayMode/AcceptanceTests.cs"
    edited.write_text(edited.read_text(encoding="utf-8") + "\n// SYNTHETIC self-test edit\n", encoding="utf-8")
    cases.append(
        run_case(
            "check_trace-edited-copy-fail",
            [PYTHON, str(TRACE), "--game", str(trace_edit), "--spec", str(FIXTURE_SPEC),
             "--xml", str(play_xml), "--scaffold", str(SCAFFOLD)],
            1,
            "[hashes]",
        )
    )
    zero_xml = TMP / "zero-tests.xml"
    zero_xml.write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<test-run id="synthetic" testcasecount="0" result="Passed" total="0" passed="0" '
        'failed="0" start-time="2026-12-10T00:03:00Z" end-time="2026-12-10T00:04:00Z">\n'
        "</test-run>\n",
        encoding="utf-8",
    )
    cases.append(
        run_case(
            "check_trace-zero-tests-fail",
            [PYTHON, str(TRACE), "--game", str(base), "--spec", str(FIXTURE_SPEC),
             "--xml", str(zero_xml), "--scaffold", str(SCAFFOLD)],
            1,
            "[zero-tests]",
        )
    )
    spec_diverged = TMP / "spec-diverged.json"
    divergent = load_json(FIXTURE_SPEC)
    for item in divergent["acceptance"]:
        if item["id"] == "AC7":
            item["check"] = "60 s slice runs at 60 fps"
    write_json(spec_diverged, divergent)
    cases.append(
        run_case(
            "check_trace-spec-semantics-fail",
            [PYTHON, str(TRACE), "--game", str(base), "--spec", str(spec_diverged),
             "--xml", str(play_xml), "--scaffold", str(SCAFFOLD)],
            1,
            "[spec]",
        )
    )

    # ---- check_spec ------------------------------------------------------
    cases.append(
        run_case(
            "check_spec-synthetic-pass",
            [PYTHON, str(SPEC), "--spec", str(FIXTURE_SPEC), "--game", str(base)],
            0,
        )
    )
    cases.append(
        run_case(
            "check_spec-pilot0-skip",
            [PYTHON, str(SPEC), "--spec", str(REPO_ROOT / "specs/pilot0.json"), "--game", str(base)],
            0,
            "SKIP historical",
        )
    )
    missing = TMP / "spec-missing-target-platform.json"
    missing_doc = load_json(FIXTURE_SPEC)
    del missing_doc["target_platform"]
    write_json(missing, missing_doc)
    missing_game = TMP / "missing-target-game"
    missing_game.mkdir(parents=True)
    shutil.copyfile(missing, missing_game / "spec.json")
    cases.append(
        run_case(
            "check_spec-missing-target-platform-fail",
            [PYTHON, str(SPEC), "--spec", str(missing), "--game", str(missing_game)],
            1,
            "[target_platform]",
        )
    )
    mismatch_game = copy_game("spec-mismatch")
    mismatch_doc = load_json(mismatch_game / "spec.json")
    mismatch_doc["title"] = "edited after copy"
    write_json(mismatch_game / "spec.json", mismatch_doc)
    cases.append(
        run_case(
            "check_spec-root-game-mismatch-fail",
            [PYTHON, str(SPEC), "--spec", str(FIXTURE_SPEC), "--game", str(mismatch_game)],
            1,
            "[game-spec]",
        )
    )

    # ---- check_quality ---------------------------------------------------
    cases.append(
        run_case(
            "check_quality-template-pass",
            [PYTHON, str(QUALITY), "--quality", str(QUALITY_TEMPLATE), "--spec", str(FIXTURE_SPEC)],
            0,
        )
    )
    quality_missing = TMP / "quality-missing-ac.json"
    quality_doc = load_json(QUALITY_TEMPLATE)
    quality_doc["acceptance"] = [ac for ac in quality_doc["acceptance"] if ac != "AC7"]
    write_json(quality_missing, quality_doc)
    cases.append(
        run_case(
            "check_quality-missing-ac-fail",
            [PYTHON, str(QUALITY), "--quality", str(quality_missing), "--spec", str(FIXTURE_SPEC)],
            1,
            "[acceptance]",
        )
    )
    quality_short = TMP / "quality-short-anchors.json"
    quality_doc = load_json(QUALITY_TEMPLATE)
    quality_doc["dimensions"][0]["anchors"] = quality_doc["dimensions"][0]["anchors"][:4]
    write_json(quality_short, quality_doc)
    cases.append(
        run_case(
            "check_quality-anchor-count-fail",
            [PYTHON, str(QUALITY), "--quality", str(quality_short), "--spec", str(FIXTURE_SPEC)],
            1,
            "[dimensions]",
        )
    )

    # ---- check_evidence positive + failure matrix ------------------------
    cases.append(
        run_case(
            "check_evidence-synthetic-pass",
            [PYTHON, str(EVIDENCE), "--game", str(base), "--spec", str(FIXTURE_SPEC),
             "--evidence", str(base / "evidence"), "--allow-synthetic"],
            0,
        )
    )
    shutil.copyfile(base / "evidence/evidence.json", OUTPUTS / "check_evidence-synthetic-pass.evidence.json")
    positive_aggregate = load_json(base / "evidence/evidence.json")
    marker_ok = positive_aggregate.get("synthetic") is True
    (OUTPUTS / "check_evidence-synthetic-aggregate-marker.txt").write_text(
        "expected --allow-synthetic aggregate to carry \"synthetic\": true\n"
        f"actual: {json.dumps(positive_aggregate.get('synthetic'))}\n\n"
        f"RESULT: {'PASS' if marker_ok else 'FAIL'}\n",
        encoding="utf-8",
    )
    print(f"{'PASS' if marker_ok else 'FAIL'} check_evidence-synthetic-aggregate-marker")
    cases.append(marker_ok)

    absolute_game = copy_game("evidence-absolute-paths")
    captures_path = absolute_game / "evidence/play/captures.json"
    captures_doc = load_json(captures_path)
    for entry in captures_doc["captures"]:
        entry["path"] = str(absolute_game / "evidence/play/captures" / f"{entry['state']}.png")
    captures_doc["clip"]["path"] = str(absolute_game / "evidence/play/clip.mp4")
    write_json(captures_path, captures_doc)
    cases.append(
        run_case(
            "check_evidence-absolute-paths-pass",
            [PYTHON, str(EVIDENCE), "--game", str(absolute_game), "--spec", str(FIXTURE_SPEC),
             "--evidence", str(absolute_game / "evidence"), "--allow-synthetic"],
            0,
        )
    )
    no_meta_game = copy_game("evidence-no-verify-meta")
    (no_meta_game / "evidence/verify-meta.json").unlink()
    cases.append(
        run_case(
            "check_evidence-no-verify-meta-pass",
            [PYTHON, str(EVIDENCE), "--game", str(no_meta_game), "--spec", str(FIXTURE_SPEC),
             "--evidence", str(no_meta_game / "evidence"), "--allow-synthetic"],
            0,
            "absent during this check",
        )
    )
    stale_meta_game = copy_game("evidence-stale-verify-meta")
    stale_meta_path = stale_meta_game / "evidence/verify-meta.json"
    stale_meta = load_json(stale_meta_path)
    stale_meta["started_at_utc"] = "2026-12-09T00:00:00Z"
    stale_meta["finished_at_utc"] = "2026-12-09T00:30:00Z"
    stale_meta["status"] = "failed"
    for phase in stale_meta["phases"]:
        if phase.get("name") == "build":
            phase["exit"] = 1
            phase["status"] = "failed"
    write_json(stale_meta_path, stale_meta)
    cases.append(
        run_case(
            "check_evidence-stale-verify-meta-pass",
            [PYTHON, str(EVIDENCE), "--game", str(stale_meta_game), "--spec", str(FIXTURE_SPEC),
             "--evidence", str(stale_meta_game / "evidence"), "--allow-synthetic"],
            0,
            "stale meta ignored",
        )
    )
    stale_git_game = copy_game("evidence-stale-verify-meta-git")
    stale_git_path = stale_git_game / "evidence/verify-meta.json"
    stale_git_meta = load_json(stale_git_path)
    stale_git_meta["started_at_utc"] = "2026-12-09T00:00:00Z"
    stale_git_meta["finished_at_utc"] = "2026-12-09T00:30:00Z"
    stale_git_meta["git_head"] = "old-revision-0000"
    write_json(stale_git_path, stale_git_meta)
    cases.append(
        run_case(
            "check_evidence-stale-verify-meta-git-pass",
            [PYTHON, str(EVIDENCE), "--game", str(stale_git_game), "--spec", str(FIXTURE_SPEC),
             "--evidence", str(stale_git_game / "evidence"), "--allow-synthetic"],
            0,
            "stale verify-meta git_head ignored",
        )
    )

    def evidence_case(name: str, gate: str, mutate) -> None:
        game = copy_game(name)
        mutate(game)
        cases.append(
            run_case(
                name,
                [PYTHON, str(EVIDENCE), "--game", str(game), "--spec", str(FIXTURE_SPEC),
                 "--evidence", str(game / "evidence"), "--no-write", "--allow-synthetic"],
                1,
                gate,
            )
        )

    def refresh_probe_hash(game: Path, index: int) -> None:
        probe_path = game / f"evidence/smoke/run{index}.json"
        meta_path = game / f"evidence/smoke/run{index}.meta.json"
        meta = load_json(meta_path)
        meta["probe_sha256"] = hashlib.sha256(probe_path.read_bytes()).hexdigest()
        write_json(meta_path, meta)

    def mutate_run1_zero_samples(game: Path) -> None:
        path = game / "evidence/smoke/run1.json"
        doc = load_json(path)
        doc["stats"]["samples"] = 0
        write_json(path, doc)
        refresh_probe_hash(game, 1)

    evidence_case("check_evidence-zero-samples-fail", "[zero-samples]", mutate_run1_zero_samples)

    def mutate_run1_short_play(game: Path) -> None:
        path = game / "evidence/smoke/run1.json"
        doc = load_json(path)
        doc["stats"]["play_frames"] = 1800
        doc["stats"]["play_seconds"] = 30.0
        write_json(path, doc)
        refresh_probe_hash(game, 1)

    evidence_case("check_evidence-short-play-fail", "[short-play]", mutate_run1_short_play)

    def mutate_empty_nonce(game: Path) -> None:
        path = game / "evidence/verify-meta.json"
        doc = load_json(path)
        doc["nonce"] = ""
        write_json(path, doc)

    evidence_case("check_evidence-empty-nonce-fail", "[nonce]", mutate_empty_nonce)

    def mutate_editor_true(game: Path) -> None:
        path = game / "evidence/smoke/run1.json"
        doc = load_json(path)
        doc["editor"] = True
        write_json(path, doc)
        meta_path = game / "evidence/smoke/run1.meta.json"
        meta = load_json(meta_path)
        meta["probe_sha256"] = hashlib.sha256(path.read_bytes()).hexdigest()
        write_json(meta_path, meta)

    evidence_case("check_evidence-editor-true-fail", "[editor]", mutate_editor_true)

    def mutate_editor_resolution(game: Path) -> None:
        path = game / "evidence/smoke/run1.json"
        doc = load_json(path)
        doc["resolution"] = {"width": 1280, "height": 720, "mode": "Windowed"}
        write_json(path, doc)
        meta_path = game / "evidence/smoke/run1.meta.json"
        meta = load_json(meta_path)
        meta["probe_sha256"] = hashlib.sha256(path.read_bytes()).hexdigest()
        write_json(meta_path, meta)

    evidence_case("check_evidence-editor-resolution-fail", "[resolution]", mutate_editor_resolution)

    def mutate_upscaled(game: Path) -> None:
        path = game / "evidence/play/captures.json"
        doc = load_json(path)
        for entry in doc["captures"]:
            if entry["state"] == "title":
                entry["upscaled"] = True
                entry["native"] = False
        write_json(path, doc)

    evidence_case("check_evidence-upscaled-capture-fail", "[upscaled]", mutate_upscaled)

    def mutate_p95(game: Path) -> None:
        values = [20.0, 21.0, 22.0]
        for index, value in enumerate(values, start=1):
            path = game / f"evidence/smoke/run{index}.json"
            doc = load_json(path)
            doc["stats"]["p95_ms"] = value
            write_json(path, doc)
            refresh_probe_hash(game, index)
        path = game / "evidence/smoke/smoke.json"
        doc = load_json(path)
        doc["p95_values_ms"] = values
        doc["p95_median_ms"] = 21.0
        write_json(path, doc)

    evidence_case("check_evidence-p95-threshold-fail", "[p95]", mutate_p95)

    def mutate_exit_code(game: Path) -> None:
        path = game / "evidence/verify-meta.json"
        doc = load_json(path)
        for phase in doc["phases"]:
            if phase.get("name") == "build":
                phase["exit"] = 1
                phase["status"] = "failed"
        doc["status"] = "failed"
        write_json(path, doc)

    evidence_case("check_evidence-exit-code-fail", "[exit-codes]", mutate_exit_code)

    def mutate_stale_nonce(game: Path) -> None:
        path = game / "evidence/smoke/run1.meta.json"
        doc = load_json(path)
        doc["nonce"] = "STALE-NONCE-0001"
        write_json(path, doc)

    evidence_case("check_evidence-stale-nonce-fail", "[nonce]", mutate_stale_nonce)

    def mutate_timestamp(game: Path) -> None:
        path = game / "evidence/build/build.json"
        doc = load_json(path)
        doc["ended_at_utc"] = "2026-12-09T00:00:00Z"
        write_json(path, doc)

    evidence_case("check_evidence-stale-timestamp-fail", "[timestamps]", mutate_timestamp)

    def mutate_clip(game: Path) -> None:
        fixture.write_clip(game / "evidence/play/clip.mp4", seconds=10)

    evidence_case("check_evidence-short-clip-fail", "[clip]", mutate_clip)

    def mutate_artifact(game: Path) -> None:
        path = game / "Builds/fixture.x86_64"
        path.write_bytes(path.read_bytes() + b"edited\n")

    evidence_case("check_evidence-artifact-hash-fail", "[artifact]", mutate_artifact)

    def mutate_trace(game: Path) -> None:
        path = game / "Assets/Tests/PlayMode/AC-MANIFEST.json"
        doc = load_json(path)
        doc["acceptance"][0]["means"] = "edited after copy"
        write_json(path, doc)

    evidence_case("check_evidence-ac-trace-fail", "[ac-trace]", mutate_trace)

    def mutate_game_spec(game: Path) -> None:
        path = game / "spec.json"
        doc = load_json(path)
        doc["title"] = "edited synthetic game spec"
        write_json(path, doc)

    evidence_case("check_evidence-game-spec-mismatch-fail", "[game-spec]", mutate_game_spec)

    def mutate_empty_build_log(game: Path) -> None:
        (game / "evidence/build/build.log").write_text("", encoding="utf-8")
        path = game / "evidence/build/build.json"
        doc = load_json(path)
        doc.pop("marker", None)
        write_json(path, doc)

    evidence_case("check_evidence-empty-build-log-fail", "[build]", mutate_empty_build_log)

    def mutate_build_time_missing(game: Path) -> None:
        path = game / "evidence/build/build.json"
        doc = load_json(path)
        doc.pop("started_at_utc", None)
        doc.pop("ended_at_utc", None)
        write_json(path, doc)

    evidence_case("check_evidence-build-time-missing-fail", "[timestamps]", mutate_build_time_missing)

    def mutate_play_probe_binding(game: Path) -> None:
        path = game / "evidence/play/runprobe.json"
        doc = load_json(path)
        doc["final"] = False
        doc["play_entries"] = 0
        doc["run_id"] = "wrong-play-run-id"
        doc["nonce_present"] = False
        doc["batch_mode"] = True
        write_json(path, doc)

    evidence_case("check_evidence-play-probe-binding-fail", "[play]", mutate_play_probe_binding)

    def mutate_duplicate_captures(game: Path) -> None:
        title = game / "evidence/play/captures/title.png"
        play = game / "evidence/play/captures/play.png"
        shutil.copyfile(title, play)
        digest = hashlib.sha256(title.read_bytes()).hexdigest()
        path = game / "evidence/play/captures.json"
        doc = load_json(path)
        for entry in doc["captures"]:
            if entry["state"] in ("title", "play"):
                entry["sha256"] = digest
        doc["checks"]["no_duplicates"] = False
        doc["checks"]["duplicate_groups"] = [{"sha256": digest, "states": ["title", "play"]}]
        write_json(path, doc)

    evidence_case("check_evidence-duplicate-captures-fail", "[captures]", mutate_duplicate_captures)

    def mutate_empty_live(game: Path) -> None:
        write_json(game / "evidence/play/live.json", {})

    evidence_case("check_evidence-empty-live-fail", "[play]", mutate_empty_live)

    def mutate_meta_omissions(game: Path) -> None:
        for index in (1, 2, 3):
            path = game / f"evidence/smoke/run{index}.meta.json"
            doc = load_json(path)
            doc.pop("input_method", None)
            doc.pop("focus_ok", None)
            doc.pop("input_sent", None)
            write_json(path, doc)
        path = game / "evidence/smoke/run1.json"
        doc = load_json(path)
        doc["stats"].pop("samples_dropped", None)
        write_json(path, doc)
        refresh_probe_hash(game, 1)

    evidence_case("check_evidence-meta-omissions-fail", "[smoke]", mutate_meta_omissions)

    def mutate_sustained_fps(game: Path) -> None:
        path = game / "evidence/smoke/run1.json"
        doc = load_json(path)
        doc["stats"]["play_frames"] = 3600
        doc["stats"]["play_seconds"] = 70.0
        write_json(path, doc)
        refresh_probe_hash(game, 1)

    evidence_case("check_evidence-sustained-fps-fail", "[short-play]", mutate_sustained_fps)

    aggregate_game = copy_game("evidence-failing-capture-aggregate")
    aggregate_png = aggregate_game / "evidence/play/captures/title.png"
    fixture.write_png(aggregate_png, (10, 10, 10), width=1280, height=720)
    aggregate_captures_path = aggregate_game / "evidence/play/captures.json"
    aggregate_captures_doc = load_json(aggregate_captures_path)
    for entry in aggregate_captures_doc["captures"]:
        if entry["state"] == "title":
            entry["width"] = 1280
            entry["height"] = 720
            entry["sha256"] = hashlib.sha256(aggregate_png.read_bytes()).hexdigest()
    write_json(aggregate_captures_path, aggregate_captures_doc)
    aggregate_case = run_case(
        "check_evidence-failing-capture-aggregate-fail",
        [PYTHON, str(EVIDENCE), "--game", str(aggregate_game), "--spec", str(FIXTURE_SPEC),
         "--evidence", str(aggregate_game / "evidence"), "--allow-synthetic"],
        1,
        "[resolution]",
    )
    aggregate_output = load_json(aggregate_game / "evidence/evidence.json")
    aggregate_captures = aggregate_output.get("captures") if isinstance(aggregate_output, dict) else None
    (OUTPUTS / "check_evidence-failing-capture-aggregate.captures.json").write_text(
        json.dumps(aggregate_captures, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )
    aggregate_assert = bool(
        isinstance(aggregate_captures, dict)
        and aggregate_captures.get("native") is False
        and aggregate_captures.get("resolution") is None
    )
    if not aggregate_assert:
        (OUTPUTS / "check_evidence-failing-capture-aggregate.assert.txt").write_text(
            "expected evidence.json captures.native=false and resolution=null\n"
            f"actual: {json.dumps(aggregate_captures, sort_keys=True)}\n",
            encoding="utf-8",
        )
    print(f"{'PASS' if aggregate_case and aggregate_assert else 'FAIL'} check_evidence-failing-capture-aggregate-assert")
    cases.append(aggregate_case and aggregate_assert)

    no_flag_game = copy_game("evidence-no-allow-synthetic")
    cases.append(
        run_case(
            "check_evidence-synthetic-flag-fail",
            [PYTHON, str(EVIDENCE), "--game", str(no_flag_game), "--spec", str(FIXTURE_SPEC),
             "--evidence", str(no_flag_game / "evidence"), "--no-write"],
            1,
            "[synthetic]",
        )
    )
    symlink_game = copy_game("evidence-symlinked-synthetic")
    symlink_target = TMP / "symlink-synthetic-target.json"
    write_json(symlink_target, {"synthetic": True, "note": "checker self-test symlink target"})
    symlink_artifact = symlink_game / "evidence/build/artifact.json"
    symlink_artifact.unlink()
    symlink_artifact.symlink_to(symlink_target)
    cases.append(
        run_case(
            "check_evidence-symlinked-synthetic-fail",
            [PYTHON, str(EVIDENCE), "--game", str(symlink_game), "--spec", str(FIXTURE_SPEC),
             "--evidence", str(symlink_game / "evidence"), "--no-write"],
            1,
            "[synthetic]",
        )
    )

    def mutate_git_revision(game: Path) -> None:
        path = game / "evidence/build/build.json"
        doc = load_json(path)
        doc["git_head"] = "different-revision"
        write_json(path, doc)

    evidence_case("check_evidence-git-revision-mismatch-fail", "[git]", mutate_git_revision)

    def mutate_clip_at_least_twenty(game: Path) -> None:
        fixture.write_clip(game / "evidence/play/clip.mp4", seconds=20)

    clip_margin_game = copy_game("evidence-clip-20s-pass")
    mutate_clip_at_least_twenty(clip_margin_game)
    clip_doc_path = clip_margin_game / "evidence/play/captures.json"
    clip_doc = load_json(clip_doc_path)
    clip_doc["clip"]["duration_seconds"] = 20.0
    write_json(clip_doc_path, clip_doc)
    cases.append(
        run_case(
            "check_evidence-clip-20s-pass",
            [PYTHON, str(EVIDENCE), "--game", str(clip_margin_game), "--spec", str(FIXTURE_SPEC),
             "--evidence", str(clip_margin_game / "evidence"), "--no-write", "--allow-synthetic"],
            0,
        )
    )

    def make_30fps_game(name: str, p95: float) -> tuple[Path, Path]:
        game = copy_game(name)
        spec = load_json(FIXTURE_SPEC)
        spec["target_fps"] = 30
        spec_path = TMP / f"{name}.json"
        payload = json.dumps(spec, indent=2, sort_keys=True) + "\n"
        spec_path.write_text(payload, encoding="utf-8")
        (game / "spec.json").write_text(payload, encoding="utf-8")
        spec_hash = hashlib.sha256(payload.encode()).hexdigest()
        verify_path = game / "evidence/verify-meta.json"
        verify_doc = load_json(verify_path)
        verify_doc["spec_sha256"] = spec_hash
        write_json(verify_path, verify_doc)
        for index in (1, 2, 3):
            run_path = game / f"evidence/smoke/run{index}.json"
            run_doc = load_json(run_path)
            run_doc["stats"]["p95_ms"] = p95
            write_json(run_path, run_doc)
            refresh_probe_hash(game, index)
        smoke_path = game / "evidence/smoke/smoke.json"
        smoke_doc = load_json(smoke_path)
        smoke_doc["target_fps"] = 30
        smoke_doc["p95_values_ms"] = [p95, p95, p95]
        smoke_doc["p95_median_ms"] = p95
        smoke_doc["thresholds"]["max_p95_ms"] = 33.3
        smoke_doc["thresholds"]["min_frames"] = 1800
        smoke_doc["spec_sha256"] = spec_hash
        write_json(smoke_path, smoke_doc)
        play_path = game / "evidence/play/play.json"
        play_doc = load_json(play_path)
        play_doc["target_fps"] = 30
        write_json(play_path, play_doc)
        return game, spec_path

    pass30_game, pass30_spec = make_30fps_game("evidence-30fps-33.3-declared-pass", 33.31)
    cases.append(
        run_case(
            "check_evidence-30fps-33.3-declared-pass",
            [PYTHON, str(EVIDENCE), "--game", str(pass30_game), "--spec", str(pass30_spec),
             "--evidence", str(pass30_game / "evidence"), "--no-write", "--allow-synthetic"],
            0,
        )
    )
    fail30_game, fail30_spec = make_30fps_game("evidence-30fps-33.40-fail", 33.40)
    cases.append(
        run_case(
            "check_evidence-30fps-33.40-fail",
            [PYTHON, str(EVIDENCE), "--game", str(fail30_game), "--spec", str(fail30_spec),
             "--evidence", str(fail30_game / "evidence"), "--no-write", "--allow-synthetic"],
            1,
            "[p95]",
        )
    )

    brief_spec = TMP / "brief-underspecified.json"
    brief_doc = load_json(FIXTURE_SPEC)
    for field in ("title", "fantasy", "core_verb", "goal", "hazard", "win", "lose",
                  "restart", "art", "audio", "done_when"):
        brief_doc[field] = ""
    brief_doc["screens"] = ["title", "play"]
    brief_doc["controls"].pop("start", None)
    write_json(brief_spec, brief_doc)
    brief_game = TMP / "brief-underspecified-game"
    brief_game.mkdir(parents=True)
    shutil.copyfile(brief_spec, brief_game / "spec.json")
    cases.append(
        run_case(
            "check_spec-underspecified-brief-fail",
            [PYTHON, str(SPEC), "--spec", str(brief_spec), "--game", str(brief_game)],
            1,
            "[brief]",
        )
    )

    passed = sum(1 for result in cases if result)
    summary = [
        "Phase 2.2 data-checker self-test summary",
        f"cases: {len(cases)}",
        f"passed: {passed}",
        f"failed: {len(cases) - passed}",
        "",
        "Synthetic fixture only; never acceptance evidence.",
        "",
    ]
    for path in sorted(OUTPUTS.glob("*.txt")):
        result_line = next((line for line in path.read_text().splitlines() if line.startswith("RESULT:")), "")
        summary.append(f"{path.name}: {result_line.split(': ', 2)[-1] if result_line else 'unknown'}")
    (OUTPUTS / "SUMMARY.txt").write_text("\n".join(summary) + "\n", encoding="utf-8")
    print(f"self-test: {passed}/{len(cases)} passed (outputs in {OUTPUTS})")
    return 0 if passed == len(cases) else 1


if __name__ == "__main__":
    sys.exit(main())
