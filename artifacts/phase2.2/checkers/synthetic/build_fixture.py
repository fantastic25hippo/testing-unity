#!/usr/bin/env python3
"""Generate the SYNTHETIC Phase 2.2 evidence fixture used only to self-test checkers.

This is not acceptance evidence and must never be copied into a real `games/<slug>`
as proof. Every JSON document carries `"synthetic": true`, the artifact is a text
placeholder with an ELF magic prefix, and the PNG/MP4 payloads are solid-color /
header-only stand-ins. The fixture deliberately mirrors the shapes written by the
Phase 2.2 producers (A verify/build, B play/captures, C smoke probe+meta) so the
pass path proves shape compatibility without Unity.

Usage:
  python3 artifacts/phase2.2/checkers/synthetic/build_fixture.py [--out DIR]

Default output is `/tmp/opencode/phase2.2-checkers-synthetic/game/`; no generated
game, Builds, Library or Logs tree is committed. Output is deterministic except
for absolute paths embedded in artifact.json/captures.json.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import struct
import sys
sys.dont_write_bytecode = True
import zlib
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO_ROOT = HERE.parents[3]
PLAY_NONCE = "SYNTHETIC-PLAY-NONCE-0001"
SMOKE_NONCES = [
    "SYNTHETIC-SMOKE-NONCE-R1",
    "SYNTHETIC-SMOKE-NONCE-R2",
    "SYNTHETIC-SMOKE-NONCE-R3",
]
STATES = ["title", "play", "win", "restart_play", "lose", "restart"]
COLORS = {
    "title": (40, 80, 160),
    "play": (20, 160, 90),
    "win": (240, 200, 40),
    "lose": (200, 40, 60),
    "restart_play": (30, 140, 120),
    "restart": (120, 60, 200),
}


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def write_json(path: Path, document: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(document, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def png_chunk(tag: bytes, payload: bytes) -> bytes:
    return (
        struct.pack(">I", len(payload))
        + tag
        + payload
        + struct.pack(">I", zlib.crc32(tag + payload) & 0xFFFFFFFF)
    )


def write_png(path: Path, rgb: tuple[int, int, int], width: int = 1920, height: int = 1080) -> None:
    row = b"\x00" + bytes(rgb) * width
    raw = row * height
    header = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    data = (
        b"\x89PNG\r\n\x1a\n"
        + png_chunk(b"IHDR", header)
        + png_chunk(b"IDAT", zlib.compress(raw, 9))
        + png_chunk(b"IEND", b"")
    )
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)


def box(tag: bytes, payload: bytes) -> bytes:
    return struct.pack(">I", 8 + len(payload)) + tag + payload


def write_clip(path: Path, seconds: int = 21) -> None:
    ftyp = box(b"ftyp", b"isom" + struct.pack(">I", 0) + b"isomiso2mp41")
    mvhd = (
        b"\x00\x00\x00\x00"
        + struct.pack(">IIII", 0, 0, 1, seconds)
        + struct.pack(">II", 0x00010000, 0x01000000)
        + b"\x00" * 10
        + struct.pack(">9I", 0x00010000, 0, 0, 0, 0x00010000, 0, 0, 0, 0x40000000)
        + b"\x00" * 24
        + struct.pack(">I", 2)
    )
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(ftyp + box(b"moov", box(b"mvhd", mvhd)))


def write_tests_xml(path: Path, mode: str, cases: list[tuple[str, str]], start: str, end: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    classname = "Scaffold.Tests.EditMode.ConfigTests" if mode == "editmode" else "Scaffold.Tests.PlayMode.AcceptanceTests"
    lines = [
        '<?xml version="1.0" encoding="utf-8"?>',
        "<!-- SYNTHETIC checker self-test XML. Not acceptance evidence. -->",
        f'<test-run id="synthetic" testcasecount="{len(cases)}" result="Passed" total="{len(cases)}" '
        f'passed="{len(cases)}" failed="0" inconclusive="0" skipped="0" asserts="0" '
        f'start-time="{start}" end-time="{end}" duration="1.0" synthetic="true">',
        f'  <test-suite type="TestFixture" name="{classname.split(".")[-1]}" fullname="{classname}" '
        f'testcasecount="{len(cases)}" result="Passed" start-time="{start}" end-time="{end}" duration="1.0">',
    ]
    for _name, method in cases:
        lines.append(
            f'    <test-case name="{method}" fullname="{classname}.{method}" methodname="{method}" '
            f'classname="{classname}" result="Passed" start-time="{start}" end-time="{end}" duration="0.1" asserts="0" />'
        )
    lines += ["  </test-suite>", "</test-run>", ""]
    path.write_text("\n".join(lines), encoding="utf-8")


def probe(
    run_id: str,
    nonce: str,
    started: str,
    p95: float,
    frames: int,
    play_frames: int,
    seconds: float,
    samples: int,
    play_entries: int = 1,
    run_serial: int = 1,
) -> dict:
    return {
        "schema": 1,
        "synthetic": True,
        "run_id": run_id,
        "nonce": nonce,
        "nonce_present": True,
        "started_at_utc": started,
        "written_at_utc": started,
        "final": True,
        "editor": False,
        "batch_mode": False,
        "product": "fixture",
        "unity_version": "6000.6.12f1",
        "scene": "Main",
        "build_index": 0,
        "output_path": f"/tmp/synthetic/{run_id}.json",
        "resolution": {"width": 1920, "height": 1080, "mode": "Windowed"},
        "stats": {
            "frames": frames,
            "play_frames": play_frames,
            "play_seconds": seconds,
            "fps": round(play_frames / seconds, 3),
            "p50_ms": round(p95 * 0.75, 3),
            "p95_ms": p95,
            "p99_ms": round(p95 * 1.2, 3),
            "mean_ms": round(p95 * 0.8, 3),
            "max_ms": round(p95 * 2, 3),
            "samples": samples,
            "samples_dropped": 0,
        },
        "state": "Playing",
        "play_entries": play_entries,
        "run_serial": run_serial,
        "state_transitions": [
            {"from": "Title", "to": "Playing", "frame": 2, "seconds": 0.03, "run_serial": 1}
            for _ in range(play_entries)
        ],
    }


def build(out: Path) -> None:
    game = out / "game"
    evidence = game / "evidence"
    game.mkdir(parents=True, exist_ok=True)

    (game / "spec.json").write_bytes((REPO_ROOT / "specs/fixture.json").read_bytes())
    for relative in ("Assets/Tests/PlayMode/AcceptanceTests.cs", "Assets/Tests/PlayMode/AC-MANIFEST.json"):
        destination = game / relative
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_bytes((REPO_ROOT / "scaffold" / relative).read_bytes())

    artifact_rel = "Builds/fixture.x86_64"
    artifact = game / artifact_rel
    artifact.parent.mkdir(parents=True, exist_ok=True)
    artifact.write_bytes(
        b"\x7fELF" + b"SYNTHETIC CHECKER SELF-TEST PLACEHOLDER - NOT A UNITY PLAYER\n" * 2
    )
    artifact_hash = sha256_file(artifact)
    artifact_bytes = artifact.stat().st_size
    spec_hash = sha256_file(REPO_ROOT / "specs/fixture.json")

    verify_start = "2026-12-10T00:00:00Z"
    verify_end = "2026-12-10T00:30:00Z"
    write_json(
        evidence / "verify-meta.json",
        {
            "schema": 1,
            "synthetic": True,
            "slug": "fixture",
            "status": "passed",
            "git_head": "synthetic-fixture",
            "started_at_utc": verify_start,
            "finished_at_utc": verify_end,
            "phases": [
                {"gate": "S1", "name": "test", "exit": 0, "status": "passed",
                 "started_at_utc": "2026-12-10T00:00:30Z", "ended_at_utc": "2026-12-10T00:04:30Z"},
                {"gate": "S11", "name": "build", "exit": 0, "status": "passed",
                 "started_at_utc": "2026-12-10T00:04:30Z", "ended_at_utc": "2026-12-10T00:06:00Z"},
                {"gate": "S3", "name": "play", "exit": 0, "status": "passed",
                 "started_at_utc": "2026-12-10T00:07:00Z", "ended_at_utc": "2026-12-10T00:12:00Z"},
                {"gate": "S8", "name": "smoke_player", "exit": 0, "status": "passed",
                 "started_at_utc": "2026-12-10T00:13:00Z", "ended_at_utc": "2026-12-10T00:18:00Z"},
            ],
        },
    )

    write_tests_xml(
        evidence / "tests" / "editmode.xml",
        "editmode",
        [(f"Config{i}", f"C{i}_Config") for i in range(1, 6)],
        "2026-12-10T00:01:00Z",
        "2026-12-10T00:02:00Z",
    )
    write_tests_xml(
        evidence / "tests" / "playmode.xml",
        "playmode",
        [
            ("AC1", "AC1_SceneBootContract"),
            ("AC2", "AC2_StartEntersPlayingOnce"),
            ("AC3", "AC3_MoveInputChangesPlayerPosition"),
            ("AC4", "AC4_HazardContactCostsHearts"),
            ("AC5", "AC5_ZeroHeartsLoses"),
            ("AC6", "AC6_AllCellsWin"),
            ("AC7", "AC7_RestartResetsTheRun"),
        ],
        "2026-12-10T00:03:00Z",
        "2026-12-10T00:04:00Z",
    )
    for name in ("editmode.log", "playmode.log"):
        (evidence / "tests" / name).write_text(
            "SYNTHETIC checker self-test log. Not acceptance evidence.\n"
            "tests passed; no compiler errors.\n",
            encoding="utf-8",
        )
    write_json(
        evidence / "tests" / "tests.json",
        {
            "schema": 1,
            "synthetic": True,
            "status": "passed",
            "editmode": {"exit": 0, "summary": "5 5 0 0 Passed"},
            "playmode": {"exit": 0, "summary": "7 7 0 0 Passed"},
        },
    )

    write_json(
        evidence / "build" / "build.json",
        {
            "schema": 1,
            "synthetic": True,
            "slug": "fixture",
            "status": "success",
            "target": "StandaloneLinux64",
            "artifact": artifact_rel,
            "artifact_sha256": artifact_hash,
            "artifact_size": artifact_bytes,
            "cli_exit": 0,
            "marker": "Build Finished, Result: Success",
            "git_head": "synthetic-fixture",
            "started_at_utc": "2026-12-10T00:04:30Z",
            "ended_at_utc": "2026-12-10T00:06:00Z",
        },
    )
    (evidence / "build" / "build.log").write_text(
        "SYNTHETIC checker self-test build log. Not acceptance evidence.\n"
        "Build Finished, Result: Success\n",
        encoding="utf-8",
    )
    write_json(
        evidence / "build" / "build-response.json",
        {"success": True, "synthetic": True, "data": {"target": "StandaloneLinux64"}, "errors": []},
    )
    write_json(
        evidence / "build" / "provenance.json",
        {
            "schema": 1,
            "synthetic": True,
            "outcome": "success",
            "exitCode": 0,
            "build": {"target": "StandaloneLinux64", "outputPath": str(artifact)},
            "editor": {"version": "6000.6.12f1"},
        },
    )
    write_json(
        evidence / "build" / "artifact.json",
        {
            "schema": 1,
            "synthetic": True,
            "path": str(artifact),
            "relative_path": artifact_rel,
            "sha256": artifact_hash,
            "size": artifact_bytes,
            "executable": True,
        },
    )

    capture_hashes = {}
    for state in STATES:
        write_png(evidence / "play" / "captures" / f"{state}.png", COLORS[state])
        capture_hashes[state] = sha256_file(evidence / "play" / "captures" / f"{state}.png")
    write_clip(evidence / "play" / "clip.mp4")
    clip_hash = sha256_file(evidence / "play" / "clip.mp4")

    write_json(
        evidence / "play" / "play.json",
        {
            "schema": 1,
            "synthetic": True,
            "passed": True,
            "failure": None,
            "slug": "fixture",
            "started_at_utc": "2026-12-10T00:07:00Z",
            "finished_at_utc": "2026-12-10T00:12:00Z",
            "exit_code": 0,
            "target_fps": 60,
            "player": {
                "run_id": "capture-synthetic-0001",
                "nonce": PLAY_NONCE,
                "exit_code": 0,
                "launch_args": ["-screen-fullscreen", "0", "-screen-width", "1920", "-screen-height", "1080"],
            },
            "native": {
                "required_width": 1920,
                "required_height": 1080,
                "fullscreen": False,
            },
            "probe": {
                "path": str(evidence / "play" / "runprobe.json"),
                "editor": False,
                "batch_mode": False,
                "resolution": {"width": 1920, "height": 1080, "mode": "Windowed"},
                "nonce_present": True,
                "nonce_matches": True,
                "final": True,
                "state": "Playing",
                "play_entries": 3,
                "run_serial": 3,
                "native": True,
            },
            "captures": {
                "manifest": str(evidence / "play" / "captures.json"),
                "passed": True,
                "required_states": STATES,
            },
            "clip": {
                "path": "clip.mp4",
                "valid": True,
                "duration_seconds": 21.0,
                "width": 1920,
                "height": 1080,
                "min_duration_seconds": 19.5,
            },
        },
    )
    write_json(
        evidence / "play" / "captures.json",
        {
            "schema": 1,
            "synthetic": True,
            "generated_at_utc": "2026-12-10T00:12:00Z",
            "required": {
                "width": 1920,
                "height": 1080,
                "states": STATES,
                "clip_min_duration_seconds": 19.5,
            },
            "passed": True,
            "captures": [
                {
                    "state": state,
                    "name": state,
                    "path": f"captures/{state}.png",
                    "present": True,
                    "valid": True,
                    "width": 1920,
                    "height": 1080,
                    "mode": "RGB",
                    "bytes": (evidence / "play" / "captures" / f"{state}.png").stat().st_size,
                    "sha256": capture_hashes[state],
                    "issues": [],
                }
                for state in STATES
            ],
            "clip": {
                "path": "clip.mp4",
                "present": True,
                "valid": True,
                "bytes": (evidence / "play" / "clip.mp4").stat().st_size,
                "sha256": clip_hash,
                "width": 1920,
                "height": 1080,
                "duration_seconds": 21.0,
                "min_duration_seconds": 19.5,
                "issues": [],
            },
            "checks": {
                "all_states_present": True,
                "missing_states": [],
                "all_native": True,
                "all_valid": True,
                "duplicate_groups": [],
                "no_duplicates": True,
                "clip_valid": True,
            },
        },
    )
    write_json(
        evidence / "play" / "live.json",
        {"schema": 1, "synthetic": True, "editor": True, "passed": True, "console_errors": 0},
    )
    write_json(
        evidence / "play" / "runprobe.json",
        probe(
            "capture-synthetic-0001",
            PLAY_NONCE,
            "2026-12-10T00:07:00Z",
            12.1,
            frames=305,
            play_frames=300,
            seconds=5.0,
            samples=300,
            play_entries=3,
            run_serial=3,
        ),
    )

    smoke_runs = [
        ("smoke-run-0001", SMOKE_NONCES[0], "2026-12-10T00:13:00Z", 12.4, 3608, 3603, 60.05, 3601),
        ("smoke-run-0002", SMOKE_NONCES[1], "2026-12-10T00:15:00Z", 14.8, 3611, 3606, 60.10, 3604),
        ("smoke-run-0003", SMOKE_NONCES[2], "2026-12-10T00:17:00Z", 13.9, 3606, 3601, 59.98, 3599),
    ]
    p95_values = []
    for index, (run_id, nonce, started, p95, frames, play_frames, seconds, samples) in enumerate(smoke_runs, start=1):
        probe_doc = probe(run_id, nonce, started, p95, frames, play_frames, seconds, samples)
        probe_path = evidence / "smoke" / f"run{index}.json"
        write_json(probe_path, probe_doc)
        write_json(
            evidence / "smoke" / f"run{index}.meta.json",
            {
                "schema": 1,
                "synthetic": True,
                "run": index,
                "run_id": run_id,
                "nonce": nonce,
                "launch_utc": started,
                "script_started_utc": "2026-12-10T00:12:50Z",
                "input_sent_utc": "2026-12-10T00:13:05Z",
                "autostart": False,
                "input_method": "xtest-space",
                "focus_ok": True,
                "input_sent": True,
                "probe_sha256": sha256_file(probe_path),
            },
        )
        p95_values.append(p95)
    median = sorted(p95_values)[1]
    write_json(
        evidence / "smoke" / "smoke.json",
        {
            "schema": 1,
            "synthetic": True,
            "kind": "smoke_player",
            "gate": "S8",
            "generated_at_utc": "2026-12-10T00:18:00Z",
            "status": "pass",
            "ok": True,
            "target_fps": 60,
            "thresholds": {
                "runs": 3,
                "min_frames": 3600,
                "min_play_seconds": 59.0,
                "max_p95_ms": 16.7,
                "p95_statistic": "median-of-3",
            },
            "p95_values_ms": p95_values,
            "p95_median_ms": median,
            "failures": [],
            "warnings": [],
            "spec_sha256": spec_hash,
        },
    )

    (out / "README.md").write_text(
        "# SYNTHETIC evidence fixture - checker self-test only\n\n"
        "This directory is generated by `build_fixture.py` to exercise the Phase 2.2\n"
        "checkers without Unity. It is **not** acceptance evidence, **not** a real game,\n"
        "and must never be copied into `games/<slug>/evidence` as proof. All JSON files\n"
        "carry `\"synthetic\": true`; PNGs are solid colors; `clip.mp4` is a header-only\n"
        "mvhd; the artifact is an ELF-magic text placeholder. Shapes mirror the A/B/C\n"
        "producer evidence so the pass path proves compatibility.\n\n"
        f"play nonce: `{PLAY_NONCE}`\n\n"
        + "\n".join(f"smoke run{i} nonce: `{nonce}`" for i, nonce in enumerate(SMOKE_NONCES, 1))
        + "\n",
        encoding="utf-8",
    )


def main() -> int:
    parser = argparse.ArgumentParser(description="Generate the synthetic Phase 2.2 checker fixture.")
    parser.add_argument(
        "--out",
        type=Path,
        default=Path("/tmp/opencode/phase2.2-checkers-synthetic"),
    )
    args = parser.parse_args()
    build(args.out)
    print(f"synthetic fixture: {args.out.resolve()}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
