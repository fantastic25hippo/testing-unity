#!/usr/bin/env python3
"""Synthetic self-tests for scripts/smoke_stats.py (checker self-tests only).

These fixtures are NOT acceptance evidence and never touch Unity or a player.
They exercise the S8 logic: valid 60/30 fps runs, median-of-3, and every named
rejection (zero play, short play, zero samples, empty nonce, autostart,
non-input-transition, Editor probe, non-native resolution, missing run,
nonce mismatch, non-final probe).

Run from the repo root:
  python3 artifacts/phase2.2/smoke/selftest/run_selftest.py
Exit 0 only when every synthetic case returns the expected verdict.
"""

from __future__ import annotations

import copy
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
from datetime import datetime, timedelta, timezone
from pathlib import Path


LABEL = "SYNTHETIC checker selftest; NOT acceptance evidence"
ROOT = Path(__file__).resolve().parents[4]
STATS = ROOT / "scripts" / "smoke_stats.py"


def utc(value: datetime) -> str:
    return value.isoformat(timespec="milliseconds").replace("+00:00", "Z")


def write_json(path: Path, payload: dict) -> str:
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "w", encoding="utf-8") as handle:
        json.dump(payload, handle, indent=2, sort_keys=True)
        handle.write("\n")
    return hashlib.sha256(path.read_bytes()).hexdigest()


def make_case(
    case_name: str,
    target_fps: int,
    p95_values: list[float],
    mutate=None,
    drop_run: int | None = None,
) -> tuple[Path, str]:
    """Create one synthetic game directory with three runs."""
    case_dir = Path(tempfile.mkdtemp(dir="/tmp/opencode", prefix=f"c-smoke-selftest-{case_name}-"))
    write_json(
        case_dir / "spec.json",
        {
            "slug": "fixture",
            "title": LABEL,
            "fantasy": LABEL,
            "target_fps": target_fps,
            "acceptance_ids": ["AC1"],
            "acceptance": [{"id": "AC1", "check": "synthetic"}],
        },
    )

    smoke_dir = case_dir / "evidence" / "smoke"
    base_script_start = datetime(2026, 12, 10, 0, 0, 0, tzinfo=timezone.utc)

    for index in (1, 2, 3):
        if drop_run == index:
            continue
        script_start = base_script_start + timedelta(seconds=(index - 1) * 120)
        nonce = f"smoke-{script_start.strftime('%Y%m%dT%H%M%SZ')}-r{index}-abcd000{index}"
        run_id = f"smoke-r{index}-{script_start.strftime('%Y%m%dT%H%M%SZ')}-abcd000{index}"

        play_seconds = 62.8 if target_fps == 60 else 62.9
        play_frames = 3780 if target_fps == 60 else 1895
        total_frames = play_frames + (240 if target_fps == 60 else 120)
        fps = round(play_frames / play_seconds, 2)
        p95 = float(p95_values[index - 1])

        probe = {
            "schema": 1,
            "run_id": run_id,
            "nonce": nonce,
            "nonce_present": True,
            "started_at_utc": utc(script_start + timedelta(seconds=4)),
            "written_at_utc": utc(script_start + timedelta(seconds=68)),
            "final": True,
            "editor": False,
            "batch_mode": False,
            "product": "fixture",
            "unity_version": "6000.6.12f1",
            "scene": "Main",
            "build_index": 0,
            "output_path": str(smoke_dir / f"run{index}.json"),
            "resolution": {"width": 1920, "height": 1080, "mode": "FullScreen"},
            "stats": {
                "frames": total_frames,
                "play_frames": play_frames,
                "play_seconds": play_seconds,
                "fps": fps,
                "p50_ms": round(max(0.1, p95 - 0.4), 2),
                "p95_ms": p95,
                "p99_ms": round(p95 + 1.2, 2),
                "mean_ms": round(max(0.1, p95 - 0.2), 2),
                "max_ms": round(p95 + 6.0, 2),
                "samples": play_frames - 1,
                "samples_dropped": 0,
            },
            "state": "Playing",
            "play_entries": 1,
            "run_serial": 1,
            "state_transitions": [
                {
                    "from": "Title",
                    "to": "Playing",
                    "frame": 120,
                    "seconds": 2.0,
                    "run_serial": 1,
                }
            ],
        }

        meta = {
            "schema": 1,
            "kind": "smoke_run",
            "run": index,
            "artifact": "<SYNTHETIC>/Builds/fixture.x86_64",
            "probe_out": str(smoke_dir / f"run{index}.json"),
            "meta": str(smoke_dir / f"run{index}.meta.json"),
            "log": str(smoke_dir / f"run{index}.log"),
            "run_id": run_id,
            "nonce": nonce,
            "script_started_utc": utc(script_start),
            "launch_utc": utc(script_start + timedelta(seconds=1.5)),
            "window_utc": utc(script_start + timedelta(seconds=3.0)),
            "input_sent_utc": utc(script_start + timedelta(seconds=4.6)),
            "input_completed_utc": utc(script_start + timedelta(seconds=4.65)),
            "close_requested_utc": utc(script_start + timedelta(seconds=66.0)),
            "exit_utc": utc(script_start + timedelta(seconds=68.2)),
            "pid": 4200 + index,
            "exit_code": 0,
            "window": {
                "id": 900000 + index,
                "title": "fixture",
                "class": "fixture",
                "geometry": {"width": 1920, "height": 1080},
            },
            "pointer": {"x": 4, "y": 4},
            "focus_ok": True,
            "input_sent": True,
            "input_method": "xtest-space",
            "autostart": False,
            "display": ":0",
            "play_seconds_requested": 60.0,
            "warmup_seconds": 2.0,
            "argv": [
                "<SYNTHETIC>/Builds/fixture.x86_64",
                "-probe-out", str(smoke_dir / f"run{index}.json"),
                "-probe-run-id", run_id,
                "-probe-nonce", nonce,
                "-screen-fullscreen", "1",
                "-screen-width", "1920",
                "-screen-height", "1080",
                "-logFile", str(smoke_dir / f"run{index}.log"),
            ],
            "env_keys": {"DISPLAY": ":0", "RUN_PROBE_AUTOSTART": "absent"},
            "probe_exists": True,
            "probe_final": True,
            "probe_state": "Playing",
            "probe_play_entries": 1,
            "errors": [],
            "ok": True,
        }

        if mutate is not None:
            mutate(index, probe, meta)

        probe_hash = write_json(smoke_dir / f"run{index}.json", probe)
        meta["probe_sha256"] = probe_hash
        write_json(smoke_dir / f"run{index}.meta.json", meta)

    return case_dir, case_name


def run_stats(case_dir: Path) -> tuple[int, str, dict | None]:
    command = [sys.executable, str(STATS), "--game", str(case_dir)]
    completed = subprocess.run(
        command,
        cwd=str(ROOT),
        capture_output=True,
        text=True,
        timeout=120,
    )
    smoke_path = case_dir / "evidence" / "smoke" / "smoke.json"
    document = None
    if smoke_path.is_file():
        try:
            document = json.loads(smoke_path.read_text(encoding="utf-8"))
        except ValueError:
            document = None
    output = completed.stdout + completed.stderr
    return completed.returncode, output, document


def check_case(
    case_dir: Path,
    expected_status: str,
    required: list[str],
    expect_zero_play: bool | None = None,
) -> list[str]:
    problems: list[str] = []
    rc, output, document = run_stats(case_dir)
    expected_rc = 0 if expected_status == "pass" else 1
    if rc != expected_rc:
        problems.append(f"exit {rc} != {expected_rc}")
    if document is None:
        problems.append("smoke.json missing or invalid")
        return problems
    if document.get("gate") != "S8":
        problems.append(f"gate {document.get('gate')!r} != 'S8'")
    if document.get("status") != expected_status:
        problems.append(f"status {document.get('status')!r} != {expected_status!r}")
    if len(document.get("runs", [])) != 3:
        problems.append(f"recorded {len(document.get('runs', []))} runs, expected 3")
    if expected_status == "pass" and document.get("failures"):
        problems.append(f"pass case has failures: {document['failures']}")
    if expected_status == "fail" and not document.get("failures"):
        problems.append("fail case has no failures")
    if expect_zero_play is not None and document.get("zero_play_frames") is not expect_zero_play:
        problems.append(f"zero_play_frames {document.get('zero_play_frames')!r} != {expect_zero_play!r}")
    haystack = output.lower() + " " + json.dumps(document.get("failures", [])).lower()
    if "traceback" in output.lower():
        problems.append("stats raised a traceback")
    for keyword in required:
        if keyword.lower() not in haystack:
            problems.append(f"missing expected keyword {keyword!r}")
    if document.get("status") == "fail" and "s8" not in haystack:
        problems.append("failure output does not name S8")
    return problems


def main() -> int:
    print(LABEL)
    print(f"stats under test: {STATS}")
    cases: list[tuple[str, Path, str, list[str], bool | None]] = []

    valid60, name = make_case("valid60", 60, [16.1, 16.4, 16.0])
    cases.append(("valid60", valid60, "pass", [], False))

    valid30, name = make_case("valid30", 30, [31.0, 31.8, 32.2])
    cases.append(("valid30", valid30, "pass", [], False))

    valid30_vsync, name = make_case("valid30-vsync", 30, [33.30, 33.31, 33.33])
    cases.append(("valid30-vsync", valid30_vsync, "pass", [], False))

    median, name = make_case("median-pass", 60, [17.3, 16.0, 16.2])
    cases.append(("median-pass", median, "pass", [], False))

    def mutate_short(index, probe, meta):
        probe["stats"]["play_frames"] = 1800
        probe["stats"]["play_seconds"] = 31.0
        probe["stats"]["samples"] = 1799
        probe["stats"]["fps"] = round(1800 / 31.0, 2)

    short_play, name = make_case("short-play", 60, [16.1, 16.2, 16.3], mutate=mutate_short)
    cases.append(("short-play", short_play, "fail", ["short play"], False))

    def mutate_zero_play(index, probe, meta):
        probe["stats"]["play_frames"] = 0
        probe["stats"]["play_seconds"] = 0.0
        probe["stats"]["samples"] = 0
        probe["stats"]["p95_ms"] = 0.0
        probe["stats"]["fps"] = 0.0
        probe["play_entries"] = 0
        probe["run_serial"] = 0
        probe["state"] = "Title"
        probe["state_transitions"] = []
        meta["probe_state"] = "Title"
        meta["probe_play_entries"] = 0

    zero_play, name = make_case("zero-play", 60, [0.0, 0.0, 0.0], mutate=mutate_zero_play)
    cases.append(("zero-play", zero_play, "fail", ["zero play frames", "empty scaffold"], True))

    def mutate_zero_samples(index, probe, meta):
        probe["stats"]["samples"] = 0
        probe["stats"]["p95_ms"] = 0.0
        probe["stats"]["samples_dropped"] = 0

    zero_samples, name = make_case("zero-samples", 60, [16.0, 16.1, 16.2], mutate=mutate_zero_samples)
    cases.append(("zero-samples", zero_samples, "fail", ["zero samples"], False))

    def mutate_empty_nonce(index, probe, meta):
        probe["nonce"] = ""
        probe["nonce_present"] = False
        meta["nonce"] = ""

    empty_nonce, name = make_case("empty-nonce", 60, [16.0, 16.1, 16.2], mutate=mutate_empty_nonce)
    cases.append(("empty-nonce", empty_nonce, "fail", ["empty nonce"], False))

    def mutate_autostart(index, probe, meta):
        meta["argv"].append("-probe-autostart")
        meta["autostart"] = True

    autostart, name = make_case("autostart-flag", 60, [16.0, 16.1, 16.2], mutate=mutate_autostart)
    cases.append(("autostart-flag", autostart, "fail", ["autostart"], False))

    def mutate_early(index, probe, meta):
        start = datetime.fromisoformat(meta["script_started_utc"].replace("Z", "+00:00"))
        meta["input_sent_utc"] = utc(start + timedelta(seconds=14))

    early, name = make_case("early-transition", 60, [16.0, 16.1, 16.2], mutate=mutate_early)
    cases.append(("early-transition", early, "fail", ["predates the xtest input", "autostart"], False))

    def mutate_editor(index, probe, meta):
        probe["editor"] = True

    editor, name = make_case("editor-probe", 60, [16.0, 16.1, 16.2], mutate=mutate_editor)
    cases.append(("editor-probe", editor, "fail", ["Editor"], False))

    def mutate_resolution(index, probe, meta):
        probe["resolution"]["width"] = 1600
        probe["resolution"]["height"] = 900

    resolution, name = make_case("resolution-1600", 60, [16.0, 16.1, 16.2], mutate=mutate_resolution)
    cases.append(("resolution-1600", resolution, "fail", ["1920x1080"], False))

    def mutate_unfinal(index, probe, meta):
        probe["final"] = False
        meta["probe_final"] = False

    unfinal, name = make_case("unfinal", 60, [16.0, 16.1, 16.2], mutate=mutate_unfinal)
    cases.append(("unfinal", unfinal, "fail", ["not final"], False))

    def mutate_wrong_pointer(index, probe, meta):
        meta["pointer"] = {"x": 100, "y": 100}

    wrong_pointer, name = make_case("wrong-pointer", 60, [16.0, 16.1, 16.2], mutate=mutate_wrong_pointer)
    cases.append(("wrong-pointer", wrong_pointer, "fail", ["pointer"], False))

    def mutate_launcher_failure(index, probe, meta):
        meta["ok"] = False
        meta["exit_code"] = 1

    launcher_failure, name = make_case(
        "launcher-not-ok", 60, [16.0, 16.1, 16.2], mutate=mutate_launcher_failure
    )
    cases.append(
        ("launcher-not-ok", launcher_failure, "fail", ["launcher did not report ok=true", "exit_code"], False)
    )

    def mutate_editor_absent(index, probe, meta):
        del probe["editor"]

    editor_absent, name = make_case(
        "editor-absent", 60, [16.0, 16.1, 16.2], mutate=mutate_editor_absent
    )
    cases.append(("editor-absent", editor_absent, "fail", ["editor flag"], False))

    def mutate_batch_absent(index, probe, meta):
        del probe["batch_mode"]

    batch_absent, name = make_case(
        "batch-mode-absent", 60, [16.0, 16.1, 16.2], mutate=mutate_batch_absent
    )
    cases.append(("batch-mode-absent", batch_absent, "fail", ["batch_mode"], False))

    def mutate_samples_dropped_absent(index, probe, meta):
        del probe["stats"]["samples_dropped"]

    samples_absent, name = make_case(
        "samples-dropped-absent", 60, [16.0, 16.1, 16.2], mutate=mutate_samples_dropped_absent
    )
    cases.append(("samples-dropped-absent", samples_absent, "fail", ["samples_dropped"], False))

    probe_sha_absent, name = make_case("probe-sha-absent", 60, [16.0, 16.1, 16.2])
    sha_smoke_dir = probe_sha_absent / "evidence" / "smoke"
    sha_meta = json.loads((sha_smoke_dir / "run1.meta.json").read_text())
    del sha_meta["probe_sha256"]
    write_json(sha_smoke_dir / "run1.meta.json", sha_meta)
    cases.append(("probe-sha-absent", probe_sha_absent, "fail", ["probe_sha256"], False))

    def mutate_stale_nonce(index, probe, meta):
        start = datetime.fromisoformat(meta["script_started_utc"].replace("Z", "+00:00"))
        stamp = (start - timedelta(seconds=240)).strftime("%Y%m%dT%H%M%SZ")
        nonce = f"smoke-{stamp}-r{index}-abcd000{index}"
        probe["nonce"] = nonce
        meta["nonce"] = nonce

    stale_nonce, name = make_case("stale-nonce", 60, [16.0, 16.1, 16.2], mutate=mutate_stale_nonce)
    cases.append(("stale-nonce", stale_nonce, "fail", ["stale nonce"], False))

    def mutate_seconds_negative(index, probe, meta):
        probe["state_transitions"][0]["seconds"] = -1

    seconds_negative, name = make_case(
        "transition-seconds-negative", 60, [16.0, 16.1, 16.2], mutate=mutate_seconds_negative
    )
    cases.append(
        ("transition-seconds-negative", seconds_negative, "fail", ["missing or negative seconds"], False)
    )

    def mutate_seconds_missing(index, probe, meta):
        del probe["state_transitions"][0]["seconds"]

    seconds_missing, name = make_case(
        "transition-seconds-missing", 60, [16.0, 16.1, 16.2], mutate=mutate_seconds_missing
    )
    cases.append(
        ("transition-seconds-missing", seconds_missing, "fail", ["missing or negative seconds"], False)
    )

    def mutate_short_59(index, probe, meta):
        probe["stats"]["play_seconds"] = 59.1
        probe["stats"]["fps"] = round(probe["stats"]["play_frames"] / 59.1, 2)

    short_59, name = make_case("short-play-59.1", 60, [16.0, 16.1, 16.2], mutate=mutate_short_59)
    cases.append(("short-play-59.1", short_59, "fail", ["short play"], False))

    p95_1672, name = make_case("p95-16.72", 60, [16.70, 16.72, 16.73])
    cases.append(("p95-16.72", p95_1672, "fail", ["p95 median-of-3"], False))

    p95_fail, name = make_case("p95-fail", 60, [17.0, 17.1, 17.2])
    cases.append(("p95-fail", p95_fail, "fail", ["p95 median-of-3"], False))

    nonce_mismatch, name = make_case("nonce-mismatch", 60, [16.0, 16.1, 16.2])
    # Rebuild this case's metadata with a nonce that does not match the probe.
    smoke_dir = nonce_mismatch / "evidence" / "smoke"
    meta = json.loads((smoke_dir / "run1.meta.json").read_text())
    meta["nonce"] = meta["nonce"][:-1] + "e"
    write_json(smoke_dir / "run1.meta.json", meta)
    cases.append(("nonce-mismatch", nonce_mismatch, "fail", ["nonce mismatch"], False))

    missing_run, name = make_case("missing-run", 60, [16.0, 16.1, 16.2], drop_run=3)
    cases.append(("missing-run", missing_run, "fail", ["missing", "run3"], False))

    failures = 0
    for case_name, case_dir, expected_status, required, expect_zero in cases:
        problems = check_case(case_dir, expected_status, required, expect_zero)
        verdict = "PASS" if not problems else "FAIL"
        print(f"[{verdict}] {case_name}: expect={expected_status} observed={expected_status if not problems else 'mismatch'}")
        for problem in problems:
            print(f"        - {problem}")
        if problems:
            failures += 1

    print(f"selftest: {len(cases) - failures}/{len(cases)} synthetic cases matched expectations")
    print(LABEL)
    for _case_name, case_dir, _expected, _required, _zero in cases:
        shutil.rmtree(case_dir, ignore_errors=True)
    return 0 if failures == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
