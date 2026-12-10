#!/usr/bin/env python3
"""Gate S8: validate three standalone-player RunProbe documents.

Reads (defaults under <game>/evidence/smoke/):
  run1.json run2.json run3.json              RunProbe final JSON per run
  run1.meta.json run2.meta.json run3.meta.json  smoke_launch.py run metadata

Checks, for target_fps 60 (thresholds shown; 30 fps halves them):
  - >=3600 total frames and >=3600 play frames, >=60.0 play seconds
  - non-zero play samples, samples_dropped == 0
  - p95 median-of-3 <=16.7 ms (exact at 60 fps; at 30 fps only, a documented
    0.05 ms rounding allowance covers 1/30 = 33.333 ms vs the displayed 33.3)
  - exactly one Play entry (play_entries == 1, one Playing transition, run_serial 1)
  - non-empty fresh nonce matching the run metadata; final standalone-player probe
  - native 1920x1080, not Editor, not batch mode
  - Space really came from XTEST after launch; no -probe-autostart for acceptance
  - pointer parked exactly at (4,4); launcher reports ok/errors=[]/exit_code 0
  - Play transition follows the input timestamp and has a valid non-negative seconds
  - probe SHA-256 is present and matches the launcher metadata (binds the sampled file)

Writes smoke.json next to the runs and exits 0 only when every check passes.
Usage:
  smoke_stats.py --game games/fixture [--spec games/fixture/spec.json] [--out ...]
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import re
import statistics
import sys
from datetime import datetime, timezone


GATE = "S8"
REQUIRED_RUNS = 3
REQUIRED_RESOLUTION = (1920, 1080)
MIN_PLAY_SECONDS = 60.0
# 1/30 = 33.333 ms; the plan's 33.3 display loses 0.033 ms. Apply this rounding
# allowance at 30 fps only. At 60 fps the 16.7 ms limit is exact.
P95_ROUNDING_TOLERANCE_MS = 0.05


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")


def read_json(path: str) -> tuple[dict | None, str | None]:
    if not os.path.isfile(path):
        return None, "missing"
    try:
        with open(path, "r", encoding="utf-8") as handle:
            value = json.load(handle)
    except (OSError, ValueError) as exc:
        return None, f"invalid JSON: {exc}"
    if not isinstance(value, dict):
        return None, "JSON root is not an object"
    return value, None


def sha256_file(path: str | None) -> str | None:
    if not path or not os.path.isfile(path):
        return None
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def parse_utc(value) -> datetime | None:
    if not isinstance(value, str) or not value:
        return None
    try:
        return datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return None


def seconds_between(later: datetime | None, earlier: datetime | None) -> float | None:
    if later is None or earlier is None:
        return None
    return (later - earlier).total_seconds()


def as_number(value, default=0.0) -> float:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return default
    number = float(value)
    return number if math.isfinite(number) else default


def as_int(value, default=0) -> int:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return default
    number = float(value)
    return int(number) if math.isfinite(number) else default


def load_spec(path: str) -> dict:
    spec, error = read_json(path)
    if spec is None:
        raise SystemExit(f"smoke_stats: cannot read spec {path}: {error}")
    return spec


def run_target_fps(spec: dict) -> int:
    raw = spec.get("target_fps", 60)
    try:
        target = int(raw)
    except (TypeError, ValueError):
        raise SystemExit(f"smoke_stats: target_fps must be 30 or 60, got {raw!r}")
    if target not in (30, 60):
        raise SystemExit(f"smoke_stats: unsupported target_fps {target} (only 30 or 60 are defined)")
    return target


def validate_run(
    index: int,
    smoke_dir: str,
    target_fps: int,
    min_frames: int,
    max_p95: float,
) -> dict:
    probe_path = os.path.join(smoke_dir, f"run{index}.json")
    meta_path = os.path.join(smoke_dir, f"run{index}.meta.json")
    probe, probe_error = read_json(probe_path)
    meta, meta_error = read_json(meta_path)

    record = {
        "run": index,
        "probe": probe_path,
        "meta": meta_path,
        "probe_exists": probe is not None,
        "probe_error": probe_error,
        "meta_exists": meta is not None,
        "meta_error": meta_error,
        "probe_sha256": sha256_file(probe_path),
        "nonce": None,
        "run_id": None,
        "final": None,
        "editor": None,
        "batch_mode": None,
        "resolution": None,
        "state": None,
        "play_entries": None,
        "run_serial": None,
        "playing_transitions": None,
        "frames": None,
        "play_frames": None,
        "play_seconds": None,
        "fps": None,
        "samples": None,
        "samples_dropped": None,
        "p50_ms": None,
        "p95_ms": None,
        "mean_ms": None,
        "max_ms": None,
        "launch_utc": None,
        "input_sent_utc": None,
        "script_started_utc": None,
        "focus_ok": None,
        "input_sent": None,
        "input_method": None,
        "autostart": None,
        "pointer": None,
        "meta_ok": None,
        "meta_errors": None,
        "exit_code": None,
        "transition_after_input_seconds": None,
        "ok": False,
        "errors": [],
    }
    errors: list[str] = record["errors"]

    if probe is None:
        errors.append(f"missing/unreadable probe {probe_path} ({probe_error})")
    if meta is None:
        errors.append(f"missing/unreadable run metadata {meta_path} ({meta_error})")

    stats = probe.get("stats") if isinstance(probe, dict) and isinstance(probe.get("stats"), dict) else {}
    resolution = probe.get("resolution") if isinstance(probe, dict) and isinstance(probe.get("resolution"), dict) else {}
    transitions = probe.get("state_transitions") if isinstance(probe, dict) and isinstance(probe.get("state_transitions"), list) else []

    if isinstance(probe, dict):
        record["nonce"] = probe.get("nonce")
        record["run_id"] = probe.get("run_id")
        record["final"] = probe.get("final")
        record["editor"] = probe.get("editor")
        record["batch_mode"] = probe.get("batch_mode")
        record["resolution"] = {
            "width": as_int(resolution.get("width")),
            "height": as_int(resolution.get("height")),
            "mode": resolution.get("mode"),
        }
        record["state"] = probe.get("state")
        record["play_entries"] = as_int(probe.get("play_entries"))
        record["run_serial"] = as_int(probe.get("run_serial"))
        record["frames"] = as_int(stats.get("frames"))
        record["play_frames"] = as_int(stats.get("play_frames"))
        record["play_seconds"] = as_number(stats.get("play_seconds"))
        record["fps"] = as_number(stats.get("fps"))
        record["samples"] = as_int(stats.get("samples"))
        record["samples_dropped"] = as_int(stats.get("samples_dropped"))
        record["p50_ms"] = as_number(stats.get("p50_ms"))
        record["p95_ms"] = as_number(stats.get("p95_ms"))
        record["mean_ms"] = as_number(stats.get("mean_ms"))
        record["max_ms"] = as_number(stats.get("max_ms"))
        record["playing_transitions"] = sum(
            1
            for item in transitions
            if isinstance(item, dict) and str(item.get("to", "")).lower() in ("play", "playing")
        )
    if isinstance(meta, dict):
        record["launch_utc"] = meta.get("launch_utc")
        record["input_sent_utc"] = meta.get("input_sent_utc")
        record["script_started_utc"] = meta.get("script_started_utc")
        record["focus_ok"] = meta.get("focus_ok")
        record["input_sent"] = meta.get("input_sent")
        record["input_method"] = meta.get("input_method")
        record["autostart"] = meta.get("autostart")
        record["pointer"] = meta.get("pointer")
        record["meta_ok"] = meta.get("ok")
        record["meta_errors"] = meta.get("errors")
        record["exit_code"] = meta.get("exit_code")
        record["window"] = meta.get("window")
        record["close_method"] = meta.get("close_method")
        record["argv"] = meta.get("argv") if isinstance(meta.get("argv"), list) else []

    if isinstance(probe, dict):
        if as_int(probe.get("schema")) != 1:
            errors.append(f"probe schema is {probe.get('schema')!r}, expected 1")
        if not isinstance(probe.get("run_id"), str) or not probe.get("run_id"):
            errors.append("empty probe run_id")
        nonce = probe.get("nonce")
        if not isinstance(nonce, str) or not nonce.strip():
            errors.append("empty nonce")
        if probe.get("nonce_present") is not True:
            errors.append("probe nonce_present is not true")
        if probe.get("final") is not True:
            errors.append("probe is not final (unclean shutdown)")
        if probe.get("editor") is not False:
            errors.append(f"probe editor flag is {probe.get('editor')!r}, expected false (standalone player)")
        if probe.get("batch_mode") is not False:
            errors.append(f"probe batch_mode flag is {probe.get('batch_mode')!r}, expected false")
        if record["resolution"]["width"] != REQUIRED_RESOLUTION[0] or record["resolution"]["height"] != REQUIRED_RESOLUTION[1]:
            errors.append(
                f"not native 1920x1080 (got {record['resolution']['width']}x{record['resolution']['height']})"
            )
        if record["frames"] < min_frames:
            errors.append(f"short run: total frames {record['frames']} < {min_frames}")
        if record["play_frames"] == 0:
            errors.append(
                f"zero play frames (Space did not start the run; state={record['state']}, "
                f"play_entries={record['play_entries']})"
            )
        elif record["play_frames"] < min_frames:
            errors.append(f"short play: play frames {record['play_frames']} < {min_frames} at {target_fps} fps")
        if record["play_seconds"] < MIN_PLAY_SECONDS:
            errors.append(f"short play: play seconds {record['play_seconds']:.2f} < {MIN_PLAY_SECONDS:.1f}")
        if record["samples"] == 0:
            errors.append("zero samples (p95 is not trustworthy)")
        if "samples_dropped" not in stats:
            errors.append("samples_dropped key is missing (sample completeness cannot be proven)")
        elif as_int(stats.get("samples_dropped"), default=-1) != 0:
            errors.append(f"sample collection dropped {record['samples_dropped']} frames")
        if record["samples"] > 0 and record["play_frames"] > 0 and record["samples"] < record["play_frames"] - 2:
            errors.append(
                f"incomplete sample set: samples {record['samples']} < play_frames {record['play_frames']} - 2"
            )
        if record["p95_ms"] <= 0.0:
            errors.append("p95 is zero (no usable samples)")
        elif record["p95_ms"] > 1000.0:
            errors.append(f"p95 is implausible: {record['p95_ms']:.2f} ms")
        if record["play_entries"] != 1:
            errors.append(f"exactly one state=Play violated: play_entries={record['play_entries']} (restart detected)")
        if record["playing_transitions"] != 1:
            errors.append(
                f"exactly one state=Play violated: {record['playing_transitions']} Playing transitions"
            )
        if record["run_serial"] != 1:
            errors.append(f"restart detected: run_serial={record['run_serial']}")
        if record["play_seconds"] > 0 and record["play_frames"] > 0:
            sustained = record["play_frames"] / record["play_seconds"]
            record["sustained_fps"] = round(sustained, 2)
            if sustained < target_fps * 0.9:
                errors.append(
                    f"declared {target_fps} fps not sustained: {sustained:.2f} fps over the play window"
                )
        else:
            record["sustained_fps"] = None

    if isinstance(meta, dict):
        argv = record["argv"]
        if any("probe-autostart" in str(item) for item in argv):
            errors.append("autostart used for acceptance: -probe-autostart in the player command")
        if record["autostart"] is not False:
            errors.append("autostart used for acceptance: run metadata does not say autostart=false")
        if record["input_method"] != "xtest-space":
            errors.append(f"start input method is {record['input_method']!r}, expected 'xtest-space'")
        if record["focus_ok"] is not True:
            errors.append("XTEST input not delivered: the player window did not take focus")
        if record["input_sent"] is not True:
            errors.append("no XTEST Space input was sent")
        if not isinstance(record["input_sent_utc"], str) or not record["input_sent_utc"]:
            errors.append("run metadata has no input_sent_utc")
        if as_int(meta.get("schema")) != 1:
            errors.append(f"run metadata schema is {meta.get('schema')!r}, expected 1")
        if as_int(meta.get("run")) != index:
            errors.append(f"run metadata says run={meta.get('run')!r}, expected {index}")
        if meta.get("nonce") != record["nonce"]:
            errors.append("nonce mismatch between probe and run metadata")
        if not isinstance(meta.get("nonce"), str) or not meta.get("nonce"):
            errors.append("empty nonce in run metadata")
        if meta.get("run_id") != record["run_id"]:
            errors.append("run_id mismatch between probe and run metadata")
        probe_sha = meta.get("probe_sha256")
        if not isinstance(probe_sha, str) or not probe_sha:
            errors.append("probe_sha256 is missing from run metadata (file cannot be bound)")
        elif probe_sha != record["probe_sha256"]:
            errors.append("probe SHA-256 does not match run metadata (file changed after launch)")
        pointer = meta.get("pointer")
        if pointer != {"x": 4, "y": 4}:
            errors.append(f"pointer is not parked exactly at (4,4): {pointer!r}")
        if meta.get("ok") is not True:
            errors.append(f"launcher did not report ok=true: {meta.get('ok')!r}")
        if meta.get("errors") != []:
            errors.append(f"launcher errors are not empty: {meta.get('errors')!r}")
        exit_code = meta.get("exit_code")
        if isinstance(exit_code, bool) or not isinstance(exit_code, (int, float)) or int(exit_code) != 0:
            errors.append(f"player exit_code is {exit_code!r}, expected 0")
        if meta.get("artifact") and isinstance(meta.get("artifact"), str):
            record["artifact"] = meta.get("artifact")

        launch = parse_utc(record["launch_utc"])
        started = parse_utc(probe.get("started_at_utc")) if isinstance(probe, dict) else None
        input_time = parse_utc(record["input_sent_utc"])
        script_start = parse_utc(record["script_started_utc"])
        written = parse_utc(probe.get("written_at_utc")) if isinstance(probe, dict) else None
        if launch is None:
            errors.append("invalid launch_utc in run metadata")
        if started is None:
            errors.append("invalid probe started_at_utc")
        if input_time is None:
            errors.append("invalid input_sent_utc in run metadata")
        if script_start is None:
            errors.append("invalid script_started_utc in run metadata")

        if launch and script_start and seconds_between(launch, script_start) is not None:
            record["launch_after_script_start_seconds"] = round(seconds_between(launch, script_start), 3)
            if seconds_between(launch, script_start) < -2.0:
                errors.append("player launched before the smoke script started (stale metadata)")

        nonce = record["nonce"] if isinstance(record["nonce"], str) else ""
        nonce_match = re.match(r"^smoke-(\d{8}T\d{6}Z)-r(\d+)-[0-9a-f]{4,}$", nonce)
        if nonce and not nonce_match:
            errors.append(
                "nonce does not carry a fresh smoke timestamp "
                "(expected smoke-YYYYMMDDTHHMMSSZ-rN-<hex>)"
            )
        elif nonce_match:
            try:
                nonce_time = datetime.strptime(nonce_match.group(1), "%Y%m%dT%H%M%SZ").replace(
                    tzinfo=timezone.utc
                )
                record["nonce_generated_utc"] = nonce_time.isoformat().replace("+00:00", "Z")
                if nonce_match.group(2) != str(index):
                    errors.append(
                        f"nonce run suffix r{nonce_match.group(2)} does not match run{index}"
                    )
                if started and abs((started - nonce_time).total_seconds()) > 900.0:
                    errors.append("stale nonce: probe started more than 15 minutes from the nonce timestamp")
                if script_start and (nonce_time - script_start).total_seconds() < -2.0:
                    # Nonce stamps have 1 s granularity; allow at most 2 s of clock
                    # granularity. A nonce from an earlier invocation is stale.
                    errors.append("stale nonce: nonce predates the smoke script invocation by more than 2 s")
                if started and nonce_time > started:
                    errors.append("nonce timestamp is after the probe started (not a fresh nonce)")
            except ValueError:
                errors.append("nonce timestamp is not a valid UTC stamp")

        if started and launch and seconds_between(started, launch) is not None:
            record["probe_start_after_launch_seconds"] = round(seconds_between(started, launch), 3)
            if seconds_between(started, launch) < -2.0:
                errors.append("probe started before its player process")
            if seconds_between(started, launch) > 120.0:
                errors.append("probe started more than 120 s after launch")
        if input_time and started and seconds_between(input_time, started) is not None:
            record["input_after_probe_start_seconds"] = round(seconds_between(input_time, started), 3)
            if seconds_between(input_time, started) < -1.0:
                errors.append("XTEST Space timestamp predates the probe start")
        if written and input_time and seconds_between(written, input_time) is not None:
            record["probe_written_after_input_seconds"] = round(seconds_between(written, input_time), 3)
            if seconds_between(written, input_time) < -1.0:
                errors.append("probe written before the XTEST input")

        if isinstance(probe, dict) and isinstance(transitions, list):
            playing = [
                item
                for item in transitions
                if isinstance(item, dict) and str(item.get("to", "")).lower() in ("play", "playing")
            ]
            if playing and started and input_time:
                raw_seconds = playing[0].get("seconds")
                if (
                    isinstance(raw_seconds, bool)
                    or not isinstance(raw_seconds, (int, float))
                    or not math.isfinite(float(raw_seconds))
                    or float(raw_seconds) < 0.0
                ):
                    errors.append(
                        "Playing transition has missing or negative seconds; "
                        "input-driven start cannot be proven"
                    )
                else:
                    seconds = float(raw_seconds)
                    transition_time = started.timestamp() + seconds
                    latency = transition_time - input_time.timestamp()
                    record["transition_after_input_seconds"] = round(latency, 3)
                    if latency < -1.0:
                        errors.append(
                            "Play transition predates the XTEST input (looks like autostart or stale evidence)"
                        )
                    if latency > 10.0:
                        errors.append(f"Play transition came {latency:.2f}s after Space; input was not delivered promptly")
            elif record["play_frames"] > 0:
                errors.append("play frames exist but no Playing state transition is recorded")

    record["ok"] = not errors
    return record


def validate(args) -> tuple[dict, int]:
    game = os.path.abspath(args.game)
    spec_path = os.path.abspath(args.spec) if args.spec else os.path.join(game, "spec.json")
    smoke_dir = os.path.abspath(args.smoke_dir) if args.smoke_dir else os.path.join(game, "evidence", "smoke")
    out_path = os.path.abspath(args.out) if args.out else os.path.join(smoke_dir, "smoke.json")

    spec = load_spec(spec_path)
    target_fps = run_target_fps(spec)
    slug = spec.get("slug") or os.path.basename(game)
    min_frames = 3600 if target_fps == 60 else 1800
    max_p95 = 16.7 if target_fps == 60 else 33.3
    p95_tolerance = 0.0 if target_fps == 60 else P95_ROUNDING_TOLERANCE_MS

    runs = [
        validate_run(index, smoke_dir, target_fps, min_frames, max_p95)
        for index in range(1, REQUIRED_RUNS + 1)
    ]

    failures: list[str] = []
    warnings: list[str] = []
    for run in runs:
        for error in run["errors"]:
            failures.append(f"S8 run{run['run']}: {error}")

    nonces = [run["nonce"] for run in runs if isinstance(run["nonce"], str) and run["nonce"]]
    if len(nonces) != REQUIRED_RUNS:
        failures.append(f"S8: expected {REQUIRED_RUNS} nonces, got {len(nonces)}")
    if len(set(nonces)) != len(nonces):
        failures.append("S8: nonces are not fresh/unique across the three runs (nonce reuse)")

    artifacts = {run.get("artifact") for run in runs if run.get("artifact")}
    if len(artifacts) > 1:
        failures.append(f"S8: runs used different artifacts: {sorted(artifacts)}")

    zero_play_frames = all(run["probe_exists"] for run in runs) and all(
        run["play_frames"] == 0 for run in runs
    )
    if zero_play_frames:
        failures.append(
            "S8: empty scaffold: zero play frames in all 3 runs (Space did not start the run; no fake start)"
        )

    p95_values = [run["p95_ms"] for run in runs]
    p95_median = None
    p95_cv_percent = None
    if len(p95_values) == REQUIRED_RUNS and all(isinstance(value, (int, float)) for value in p95_values):
        p95_median = sorted(p95_values)[1]
        mean = statistics.mean(p95_values)
        if len(p95_values) > 1 and mean > 0:
            p95_cv_percent = round(statistics.stdev(p95_values) / mean * 100.0, 2)
        if p95_median > max_p95 + p95_tolerance:
            failures.append(
                f"S8: p95 median-of-3 {p95_median:.2f} ms > {max_p95:.1f} ms at {target_fps} fps"
            )
        if p95_cv_percent is not None and p95_cv_percent > 20.0:
            warnings.append(
                f"p95 coefficient of variation is {p95_cv_percent:.2f}% (>20%); all three runs are recorded"
            )

    status = "pass" if not failures else "fail"
    document = {
        "schema": 1,
        "kind": "smoke_player",
        "gate": GATE,
        "generated_at_utc": utc_now(),
        "status": status,
        "ok": status == "pass",
        "game": game,
        "spec": spec_path,
        "spec_sha256": sha256_file(spec_path),
        "slug": slug,
        "target_fps": target_fps,
        "resolution_required": {"width": REQUIRED_RESOLUTION[0], "height": REQUIRED_RESOLUTION[1]},
        "thresholds": {
            "runs": REQUIRED_RUNS,
            "min_frames": min_frames,
            "min_play_seconds": MIN_PLAY_SECONDS,
            "max_p95_ms": max_p95,
            "p95_comparison_limit_ms": round(max_p95 + p95_tolerance, 6),
            "p95_rounding_tolerance_ms": p95_tolerance,
            "p95_statistic": "median-of-3",
        },
        "artifacts": sorted(artifacts) if artifacts else [],
        "zero_play_frames": zero_play_frames,
        "p95_values_ms": p95_values,
        "p95_median_ms": p95_median,
        "p95_cv_percent": p95_cv_percent,
        "failures": failures,
        "warnings": warnings,
        "runs": runs,
    }

    os.makedirs(os.path.dirname(out_path) or ".", exist_ok=True)
    temporary = out_path + ".tmp"
    with open(temporary, "w", encoding="utf-8") as handle:
        json.dump(document, handle, indent=2, sort_keys=True)
        handle.write("\n")
    os.replace(temporary, out_path)

    print(f"smoke_stats: {GATE} target_fps={target_fps} min_frames={min_frames} max_p95={max_p95:.1f}ms")
    for run in runs:
        p95_text = f"{run['p95_ms']:.2f}" if isinstance(run["p95_ms"], (int, float)) else "n/a"
        seconds_text = (
            f"{run['play_seconds']:.2f}"
            if isinstance(run["play_seconds"], (int, float))
            else "n/a"
        )
        resolution = run["resolution"] or {}
        res_text = f"{resolution.get('width', '?')}x{resolution.get('height', '?')}"
        print(
            f"smoke_stats: run{run['run']} frames={run['frames']} play_frames={run['play_frames']} "
            f"play_seconds={seconds_text} samples={run['samples']} "
            f"p95={p95_text}ms entries={run['play_entries']} "
            f"state={run['state']} res={res_text} "
            f"nonce={run['nonce']!r} ok={run['ok']}"
        )
    if p95_median is not None:
        print(f"smoke_stats: p95 median-of-3={p95_median:.2f}ms cv={p95_cv_percent}%")
    for warning in warnings:
        print(f"smoke_stats: WARN {warning}")
    print(f"smoke_stats: wrote {out_path}")

    if status == "pass":
        print(f"smoke_stats: PASS {GATE}")
        return document, 0
    print(f"smoke_stats: FAIL {GATE}")
    for failure in failures:
        print(f"  - {failure}")
    return document, 1


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--game", required=True)
    parser.add_argument("--spec", default=None)
    parser.add_argument("--smoke-dir", default=None)
    parser.add_argument("--out", default=None)
    args = parser.parse_args(argv)
    _document, code = validate(args)
    return code


if __name__ == "__main__":
    sys.exit(main())
