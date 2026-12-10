#!/usr/bin/env python3
"""check_evidence.py - validate the Phase 2.2 shared evidence layout.

Fixed layout under $GAME/evidence:

  verify-meta.json
  tests/editmode.xml, tests/playmode.xml, tests/*.log, tests/tests.json
  build/build.json, build.log, build-response.json, provenance.json, artifact.json
  play/play.json, captures.json, live.json, runprobe.json, clip.mp4,
  play/captures/{title,play,win,lose,restart_play,restart}.png
  smoke/run1.json, run2.json, run3.json, run1.meta.json, run2.meta.json,
  run3.meta.json, smoke.json

Accepted producer shapes are documented in artifacts/phase2.2/checkers/README.md.
The checker rejects zero test cases, zero frame samples, short play, empty or
reused nonces, editor=true player probes, non-1920x1080 or upscaled/Editor
captures, non-zero exit codes, out-of-window or out-of-order timestamps, a p95
median over the target-fps threshold, AC trace failures, and an artifact hash
mismatch. Only a standalone player probe (editor=false, resolution 1920x1080)
can satisfy the capture gate; `play/live.json` is the live-Editor record.

On exit 0 the checker writes `$GAME/evidence/evidence.json` as the aggregate.
It hashes files itself and never trusts a game-writable digest.

Usage:
  scripts/check_evidence.py --game GAMES/<slug> --spec specs/<slug>.json \
    --evidence GAMES/<slug>/evidence [--no-write]

Exit codes: 0 pass, 1 named gate failure, 2 usage/IO error.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import statistics
import struct
import subprocess
import sys
sys.dont_write_bytecode = True
import xml.etree.ElementTree as ET
from datetime import datetime, timedelta, timezone
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parent
sys.path.insert(0, str(SCRIPT_DIR))
import check_trace  # noqa: E402

CAPTURE_STATES = ["title", "play", "win", "lose", "restart_play", "restart"]
NATIVE_RESOLUTION = (1920, 1080)
MIN_CLIP_SECONDS = 20.0
PLAY_SECONDS_FLOOR = 59.0
P95_THRESHOLD = {30: 33.35, 60: 16.7}
REQUIRED_FILES = [
    "tests/editmode.xml",
    "tests/playmode.xml",
    "build/build.json",
    "build/build.log",
    "build/build-response.json",
    "build/provenance.json",
    "build/artifact.json",
    "play/play.json",
    "play/captures.json",
    "play/live.json",
    "play/runprobe.json",
    "play/clip.mp4",
    "smoke/run1.json",
    "smoke/run2.json",
    "smoke/run3.json",
    "smoke/run1.meta.json",
    "smoke/run2.meta.json",
    "smoke/run3.meta.json",
    "smoke/smoke.json",
]


def contains_synthetic(value: object) -> bool:
    if isinstance(value, dict):
        if value.get("synthetic") is True:
            return True
        return any(contains_synthetic(item) for item in value.values())
    if isinstance(value, list):
        return any(contains_synthetic(item) for item in value)
    return False


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def load_object(path: Path, label: str, errors: list[str]) -> dict | None:
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
        errors.append(f"[{label}] cannot read JSON {path}: {exc}")
        return None
    if not isinstance(document, dict):
        errors.append(f"[{label}] {path} must contain a JSON object")
        return None
    return document


def parse_time(value: object) -> datetime | None:
    if not isinstance(value, str) or not value.strip():
        return None
    text = value.strip()
    if text.endswith("Z"):
        text = text[:-1] + "+00:00"
    try:
        parsed = datetime.fromisoformat(text)
    except ValueError:
        return None
    if parsed.tzinfo is None:
        parsed = parsed.replace(tzinfo=timezone.utc)
    return parsed.astimezone(timezone.utc)


def time_from(
    mapping: dict,
    keys: tuple[str, ...],
    label: str,
    errors: list[str],
    required: bool = True,
) -> datetime | None:
    for key in keys:
        if key in mapping:
            parsed = parse_time(mapping[key])
            if parsed is None:
                errors.append(f"[timestamps] {label}.{key} is not ISO-8601: {mapping[key]!r}")
                return None
            return parsed
    if required:
        errors.append(f"[timestamps] {label} is missing one of {', '.join(keys)}")
    return None


def resolution_of(probe: dict) -> tuple[int | None, int | None, str | None]:
    resolution = probe.get("resolution")
    if isinstance(resolution, dict):
        width = resolution.get("width")
        height = resolution.get("height")
        mode = resolution.get("mode")
        return (
            width if isinstance(width, int) and not isinstance(width, bool) else None,
            height if isinstance(height, int) and not isinstance(height, bool) else None,
            mode if isinstance(mode, str) else None,
        )
    width = probe.get("width")
    height = probe.get("height")
    return (
        width if isinstance(width, int) and not isinstance(width, bool) else None,
        height if isinstance(height, int) and not isinstance(height, bool) else None,
        None,
    )


def stats_of(probe: dict) -> dict:
    stats = probe.get("stats")
    return stats if isinstance(stats, dict) else probe


def extract_probe(document: dict) -> tuple[dict, dict]:
    for key in ("probe", "runprobe", "run_probe"):
        nested = document.get(key)
        if isinstance(nested, dict):
            return nested, document
    return document, document


def number(value: object) -> float | None:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return None
    return float(value)


def integer(value: object) -> int | None:
    if isinstance(value, bool) or not isinstance(value, int):
        return None
    return value


def test_run(path: Path, label: str, errors: list[str]) -> tuple[int, datetime | None, datetime | None]:
    try:
        tree = ET.parse(path)
    except (OSError, ET.ParseError) as exc:
        errors.append(f"[tests] cannot parse {label} XML {path}: {exc}")
        return 0, None, None
    root = tree.getroot()
    if root.tag != "test-run":
        errors.append(f"[tests] {label} root element is {root.tag!r}, expected 'test-run'")
        return 0, None, None
    cases = list(root.iter("test-case"))
    if not cases:
        errors.append(f"[zero-tests] {label} XML contains zero test cases")
    declared = root.get("testcasecount")
    try:
        declared_count = int(declared) if declared is not None else len(cases)
    except ValueError:
        errors.append(f"[tests] {label} testcasecount is not an integer: {declared!r}")
        declared_count = len(cases)
    if declared_count != len(cases):
        errors.append(f"[tests] {label} testcasecount {declared_count} != {len(cases)} test-case elements")
    for case in cases:
        result = case.get("result")
        if result != "Passed":
            errors.append(f"[tests] {label} test {case.get('fullname') or case.get('name')!r} result {result!r}")
    if root.get("result") != "Passed":
        errors.append(f"[tests] {label} test-run result {root.get('result')!r}, expected 'Passed'")
    start = parse_time(root.get("start-time"))
    end = parse_time(root.get("end-time"))
    if root.get("start-time") is None:
        errors.append(f"[timestamps] {label} XML has no start-time")
    elif start is None:
        errors.append(f"[timestamps] {label} start-time is not parseable")
    if root.get("end-time") is None:
        errors.append(f"[timestamps] {label} XML has no end-time")
    elif end is None:
        errors.append(f"[timestamps] {label} end-time is not parseable")
    if start and end and start > end:
        errors.append(f"[timestamps] {label} start-time after end-time")
    return len(cases), start, end


def png_size(path: Path) -> tuple[int, int] | None:
    try:
        with path.open("rb") as handle:
            header = handle.read(24)
    except OSError:
        return None
    if len(header) < 24 or header[:8] != b"\x89PNG\r\n\x1a\n" or header[12:16] != b"IHDR":
        return None
    width, height = struct.unpack(">II", header[16:24])
    return int(width), int(height)


def clip_duration(path: Path) -> float | None:
    try:
        process = subprocess.run(
            [
                "ffprobe",
                "-v",
                "error",
                "-show_entries",
                "format=duration:stream=duration",
                "-of",
                "json",
                str(path),
            ],
            capture_output=True,
            text=True,
            timeout=20,
            check=False,
        )
        if process.returncode == 0:
            payload = json.loads(process.stdout or "{}")
            candidates = []
            fmt = payload.get("format") if isinstance(payload, dict) else None
            if isinstance(fmt, dict):
                candidates.append(fmt.get("duration"))
            for stream in payload.get("streams") or []:
                if isinstance(stream, dict):
                    candidates.append(stream.get("duration"))
            for value in candidates:
                try:
                    duration = float(value)
                except (TypeError, ValueError):
                    continue
                if duration > 0:
                    return duration
    except (OSError, subprocess.TimeoutExpired, json.JSONDecodeError):
        pass

    try:
        data = path.read_bytes()
    except OSError:
        return None
    index = data.find(b"mvhd")
    if index < 0 or index + 24 > len(data):
        return None
    try:
        version = data[index + 4]
        if version == 0:
            timescale = struct.unpack(">I", data[index + 16:index + 20])[0]
            duration = struct.unpack(">I", data[index + 20:index + 24])[0]
        elif version == 1 and index + 36 <= len(data):
            timescale = struct.unpack(">I", data[index + 24:index + 28])[0]
            duration = struct.unpack(">Q", data[index + 28:index + 36])[0]
        else:
            return None
    except struct.error:
        return None
    if timescale <= 0:
        return None
    return duration / timescale


def resolve_under(root: Path, candidates: list[Path], label: str, errors: list[str]) -> Path | None:
    resolved_root = root.resolve()
    for candidate in candidates:
        try:
            resolved = candidate.resolve()
        except OSError:
            continue
        if resolved_root not in resolved.parents and resolved != resolved_root:
            errors.append(f"[{label}] {candidate} escapes {root}")
            return None
        if resolved.is_file():
            if resolved.is_symlink():
                errors.append(f"[{label}] {candidate} is a symlink")
                return None
            return resolved
    errors.append(f"[{label}] missing file; tried {', '.join(str(candidate) for candidate in candidates)}")
    return None


def same_artifact(declared: str, artifact_rel: str) -> bool:
    value = declared.replace("\\", "/")
    if value == artifact_rel or value.endswith("/" + artifact_rel):
        return True
    return Path(value).name == Path(artifact_rel).name


def load_versions() -> dict[str, str]:
    values: dict[str, str] = {}
    try:
        text = (REPO_ROOT / "unity/versions.env").read_text(encoding="utf-8")
    except OSError:
        return values
    for line in text.splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        values[key.strip()] = value.strip()
    return values


def verify_identity_metadata(verify: dict, result: dict, errors: list[str]) -> None:
    run_id = verify.get("run_id") or verify.get("verify_run_id")
    if run_id is not None:
        if not isinstance(run_id, str) or len(run_id.strip()) < 8:
            errors.append("[verify-meta] run_id must be at least 8 characters")
        else:
            result["verify_run_id"] = run_id

    nonce = verify["nonce"] if "nonce" in verify else verify.get("evidence_nonce")
    if nonce is not None:
        if not isinstance(nonce, str) or len(nonce.strip()) < 8:
            errors.append("[nonce] verify-meta nonce is empty or too short")
        else:
            result["nonces"]["verify"] = nonce


def verify_exit_codes(verify: dict, errors: list[str]) -> None:
    if verify.get("status") is not None and verify.get("status") not in ("passed", "pass", "success"):
        errors.append(f"[verify-meta] status {verify.get('status')!r}, expected passed")

    required_groups = {
        "test": ("test", "tests"),
        "build": ("build",),
        "play": ("play", "play_verify"),
        "smoke": ("smoke", "smoke_player"),
    }
    codes = verify.get("exit_codes") or verify.get("exits") or verify.get("exit")
    if isinstance(codes, dict):
        normalised = {str(key): value for key, value in codes.items()}
        known = {alias for aliases in required_groups.values() for alias in aliases}
        for label, aliases in required_groups.items():
            found = next((alias for alias in aliases if alias in normalised), None)
            if found is None:
                errors.append(f"[exit-codes] verify-meta missing {label} exit code")
                continue
            value = normalised[found]
            if not isinstance(value, int) or isinstance(value, bool):
                errors.append(f"[exit-codes] {label} exit code is not an integer: {value!r}")
            elif value != 0:
                errors.append(f"[exit-codes] {label} exit code {value}, expected 0")
        for key, value in normalised.items():
            if key not in known and isinstance(value, int) and not isinstance(value, bool) and value != 0:
                errors.append(f"[exit-codes] {key} exit code {value}, expected 0")
        return

    phases = verify.get("phases")
    if isinstance(phases, list) and phases:
        names: dict[str, object] = {}
        required_aliases = {alias for aliases in required_groups.values() for alias in aliases}
        for phase in phases:
            if not isinstance(phase, dict):
                errors.append("[exit-codes] verify-meta phases entry is not an object")
                continue
            name = phase.get("name")
            if isinstance(name, str):
                names[name] = phase.get("exit")
            exit_code = phase.get("exit")
            if (
                isinstance(name, str)
                and name not in required_aliases
                and isinstance(exit_code, int)
                and not isinstance(exit_code, bool)
                and exit_code != 0
            ):
                errors.append(f"[exit-codes] phase {name!r} exit {exit_code}, expected 0")
            status = phase.get("status")
            if isinstance(status, str) and status not in ("passed", "pass", "success"):
                errors.append(f"[exit-codes] phase {name!r} status {status!r}")
        for label, aliases in required_groups.items():
            found = next((alias for alias in aliases if alias in names), None)
            if found is None:
                errors.append(f"[exit-codes] verify-meta phases missing {label}")
            elif names[found] != 0:
                errors.append(f"[exit-codes] phase {found!r} exit {names[found]!r}, expected 0")
        return
    errors.append("[exit-codes] verify-meta has neither exit_codes nor phases")


def evaluate(game: Path, spec_path: Path, evidence: Path, allow_synthetic: bool = False) -> dict:
    errors: list[str] = []
    warnings: list[str] = []
    result: dict = {
        "ok": False,
        "allow_synthetic": allow_synthetic,
        "errors": errors,
        "warnings": warnings,
        "states": [],
        "captures": 0,
        "captures_native": False,
        "test_counts": {},
        "smoke_runs": 0,
        "median_p95_ms": None,
        "threshold_ms": None,
        "target_fps": None,
        "target_platform": None,
        "artifact": None,
        "ac_trace": None,
        "verify_run_id": None,
        "verify_identity": {},
        "nonces": {},
        "timestamps": {},
        "build": {},
        "play": {},
        "smoke": {},
    }

    for label, path in (("game", game), ("spec", spec_path), ("evidence", evidence)):
        if not path.exists():
            errors.append(f"[layout] {label} path does not exist: {path}")
    if errors:
        return result
    if not evidence.is_dir():
        errors.append(f"[layout] evidence is not a directory: {evidence}")
        return result

    for name in REQUIRED_FILES:
        if not (evidence / name).is_file():
            errors.append(f"[layout] missing evidence file {name}")
    for state in CAPTURE_STATES:
        capture = evidence / "play" / "captures" / f"{state}.png"
        if not capture.is_file():
            errors.append(f"[layout] missing capture {capture.relative_to(evidence)}")
    if any(message.startswith("[layout] missing evidence file") for message in errors):
        return result

    if not allow_synthetic:
        for path in sorted(evidence.rglob("*.json")):
            if path.name == "evidence.json":
                continue
            if path.is_symlink():
                errors.append(
                    f"[synthetic] evidence JSON {path.relative_to(evidence)} is a symlink; "
                    "refusing to trust it"
                )
                break
            try:
                document = json.loads(path.read_text(encoding="utf-8"))
            except (OSError, UnicodeDecodeError, json.JSONDecodeError):
                continue
            if contains_synthetic(document):
                errors.append(
                    f"[synthetic] {path.relative_to(evidence)} is marked synthetic; "
                    "real acceptance requires --allow-synthetic"
                )
                break

    try:
        spec = json.loads(spec_path.read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
        errors.append(f"[spec] cannot read {spec_path}: {exc}")
        return result
    if not isinstance(spec, dict):
        errors.append("[spec] root must be a JSON object")
        return result

    slug = spec.get("slug") if isinstance(spec.get("slug"), str) else game.name
    target_fps = spec.get("target_fps", 60)
    if target_fps not in (30, 60):
        errors.append(f"[spec] target_fps {target_fps!r} must be 30 or 60")
        return result
    target_platform = spec.get("target_platform", "StandaloneLinux64")
    artifact_rel = spec.get("artifact") or f"Builds/{slug}.x86_64"
    if not isinstance(artifact_rel, str) or Path(artifact_rel).is_absolute() or ".." in Path(artifact_rel).parts:
        errors.append(f"[artifact] spec artifact {artifact_rel!r} must be a relative path without '..'")
        artifact_rel = f"Builds/{slug}.x86_64"
    threshold = P95_THRESHOLD[target_fps]
    four = NATIVE_RESOLUTION
    versions = load_versions()
    result["target_fps"] = target_fps
    result["target_platform"] = target_platform
    result["threshold_ms"] = threshold
    result["verify_identity"] = {"slug": slug}

    game_spec = game / "spec.json"
    if not game_spec.is_file():
        errors.append(f"[game-spec] missing {game_spec}")
    elif game_spec.is_symlink():
        errors.append(f"[game-spec] {game_spec} is a symlink")
    else:
        root_spec_hash = sha256_file(spec_path)
        game_spec_hash = sha256_file(game_spec)
        if root_spec_hash != game_spec_hash:
            errors.append(
                f"[game-spec] game spec sha256 {game_spec_hash} != root spec {root_spec_hash}"
            )

    # ---- verify-meta -----------------------------------------------------
    verify_path = evidence / "verify-meta.json"
    verify = load_object(verify_path, "verify-meta", errors) if verify_path.is_file() else None
    verify_start = verify_end = None
    if verify is None:
        warnings.append(
            "[verify-meta] absent during this check; window and exit status are derived "
            "from stage evidence (tests.json/build.json/play.json/smoke.json)"
        )
        result["verify_identity"]["source"] = "stage-evidence"
    else:
        result["verify_identity"]["source"] = "verify-meta"
        verify_identity_metadata(verify, result, errors)
        verify_start = time_from(
            verify,
            ("started_at_utc", "started_at", "start", "started"),
            "verify-meta",
            errors,
        )
        verify_end = time_from(
            verify,
            ("finished_at_utc", "finished_at", "end", "finished"),
            "verify-meta",
            errors,
        )
        if verify_start and verify_end and verify_start > verify_end:
            errors.append("[timestamps] verify-meta starts after it finishes")
        if verify_start:
            result["verify_identity"]["started_at_utc"] = verify_start.isoformat()
        if verify_end:
            result["verify_identity"]["finished_at_utc"] = verify_end.isoformat()
        if isinstance(verify.get("git_head"), str):
            result["verify_identity"]["git_head"] = verify["git_head"]
        declared_spec = verify.get("spec_sha256")
        if isinstance(declared_spec, str) and declared_spec != sha256_file(spec_path):
            errors.append("[verify-meta] spec_sha256 does not match --spec")

    observed_times: list[tuple[str, datetime | None]] = []

    def observe(value: datetime | None, label: str) -> None:
        observed_times.append((label, value))

    # ---- tests -----------------------------------------------------------
    edit_count, edit_start, edit_end = test_run(evidence / "tests" / "editmode.xml", "editmode", errors)
    play_count, xml_play_start, xml_play_end = test_run(evidence / "tests" / "playmode.xml", "playmode", errors)
    result["test_counts"] = {"editmode": edit_count, "playmode": play_count}
    observe(edit_start, "editmode start")
    observe(edit_end, "editmode end")
    observe(xml_play_start, "playmode start")
    observe(xml_play_end, "playmode end")
    if edit_start and xml_play_start and edit_start > xml_play_start:
        errors.append("[timestamps] editmode starts after playmode")

    tests_json = load_object(evidence / "tests" / "tests.json", "tests", errors)
    if tests_json is not None:
        if tests_json.get("status") is not None and tests_json.get("status") not in ("passed", "pass", "success"):
            errors.append(f"[tests] tests.json status {tests_json.get('status')!r}")

    log_files = sorted((evidence / "tests").glob("*.log"))
    if not log_files:
        errors.append("[tests] no test log (*.log) under evidence/tests")
    for log in log_files:
        if log.is_symlink():
            errors.append(f"[tests] {log.name} is a symlink")
            continue
        try:
            text = log.read_text(encoding="utf-8", errors="replace")
        except OSError as exc:
            errors.append(f"[tests] cannot read {log}: {exc}")
            continue
        if "error CS" in text or "Compilation failed" in text:
            errors.append(f"[tests] compiler error marker in {log.name}")

    trace = check_trace.evaluate(game, spec_path, evidence / "tests" / "playmode.xml", REPO_ROOT / "scaffold")
    result["ac_trace"] = {
        "ok": trace["ok"],
        "ids": trace["ids"],
        "test_count": trace["test_count"],
        "passed_count": trace["passed_count"],
    }
    for message in trace["errors"]:
        errors.append(f"[ac-trace] {message}")

    # ---- build -----------------------------------------------------------
    build_json = load_object(evidence / "build" / "build.json", "build", errors)
    provenance = load_object(evidence / "build" / "provenance.json", "build", errors)
    artifact_meta = load_object(evidence / "build" / "artifact.json", "build", errors)
    build_time = None
    build_target = None
    build_artifact = None
    build_sha = None
    build_size = None
    if build_json is not None:
        status = build_json.get("status")
        if status is not None and status not in ("success", "passed", "pass"):
            errors.append(f"[build] build.json status {status!r}, expected success")
        if build_json.get("success") is False:
            errors.append("[build] build.json reports success=false")
        if isinstance(build_json.get("errors"), list) and build_json["errors"]:
            errors.append(f"[build] build.json reports {len(build_json['errors'])} errors")
        cli_exit = build_json.get("cli_exit")
        if cli_exit is not None and cli_exit != 0:
            errors.append(f"[build] build.json cli_exit {cli_exit!r}, expected 0")
        marker = build_json.get("marker")
        if isinstance(marker, str) and "Success" not in marker:
            errors.append(f"[build] build.json marker {marker!r}, expected success")
        build_target = build_json.get("target") or build_json.get("target_platform")
        build_artifact = build_json.get("artifact")
        build_sha = build_json.get("artifact_sha256")
        build_size = build_json.get("artifact_size")
        build_time = time_from(
            build_json,
            ("ended_at_utc", "finished_at_utc", "ended_at"),
            "build/build.json",
            errors,
            required=False,
        )
        if build_time is None:
            build_time = time_from(
                build_json,
                ("started_at_utc", "started_at"),
                "build/build.json",
                errors,
                required=False,
            )

    try:
        build_log = (evidence / "build" / "build.log").read_text(encoding="utf-8", errors="replace")
    except OSError as exc:
        errors.append(f"[build] cannot read build.log: {exc}")
        build_log = ""
    if not build_log.strip():
        errors.append("[build] build.log is empty or missing")
    else:
        if "Build Finished, Result: Success" not in build_log:
            errors.append('[build] build.log lacks "Build Finished, Result: Success"')
        if "Build Finished, Result: Failure" in build_log or "BuildFailedException" in build_log:
            errors.append("[build] build.log records a failed build")
        if "error CS" in build_log:
            errors.append("[build] build.log contains compiler errors")

    response_text = ""
    try:
        response_text = (evidence / "build" / "build-response.json").read_text(encoding="utf-8", errors="replace")
    except OSError as exc:
        errors.append(f"[build] cannot read build-response.json: {exc}")
    if response_text:
        try:
            payload = json.loads(response_text)
        except json.JSONDecodeError:
            payload = None
        if isinstance(payload, dict):
            if payload.get("success") is False or payload.get("status") == "failed":
                errors.append("[build] build-response.json reports failure")
            if isinstance(payload.get("errors"), list) and payload["errors"]:
                errors.append("[build] build-response.json reports errors")

    if provenance is not None:
        if provenance.get("outcome") is not None and provenance.get("outcome") != "success":
            errors.append(f"[build] provenance outcome {provenance.get('outcome')!r}")
        exit_code = provenance.get("exitCode")
        if exit_code is not None and exit_code != 0:
            errors.append(f"[build] provenance exitCode {exit_code!r}, expected 0")
        if provenance.get("editor") is True:
            errors.append("[build] provenance editor=true; the build must be batch/standalone")
        if provenance.get("batch_mode") is False:
            errors.append("[build] provenance batch_mode=false")
        unity_build = provenance.get("build") if isinstance(provenance.get("build"), dict) else {}
        unity_editor = provenance.get("editor") if isinstance(provenance.get("editor"), dict) else {}
        if build_target is None:
            build_target = unity_build.get("target") or provenance.get("target_platform") or provenance.get("target")
        if build_artifact is None:
            build_artifact = provenance.get("artifact") or provenance.get("artifact_path") or unity_build.get("outputPath")
        if build_time is None:
            build_time = time_from(
                provenance,
                ("built_at", "timestamp", "finished_at_utc", "ended_at_utc"),
                "build/provenance.json",
                errors,
                required=False,
            )
        if build_time is not None:
            observe(build_time, "build")
        expected_editor = versions.get("UNITY_EDITOR")
        declared_editor = unity_editor.get("version") if isinstance(unity_editor, dict) else None
        if expected_editor and declared_editor and declared_editor != expected_editor:
            errors.append(f"[build] provenance editor {declared_editor!r} != versions.env {expected_editor!r}")
        declared_nonce = provenance.get("nonce")
        if declared_nonce is not None and result["nonces"].get("verify") and declared_nonce != result["nonces"]["verify"]:
            errors.append("[nonce] build provenance nonce does not match verify-meta nonce (stale)")
        result_text = provenance.get("result")
        if isinstance(result_text, str) and result_text.lower() != "success":
            errors.append(f"[build] provenance result {result_text!r}, expected Success")
        if provenance.get("success") is False:
            errors.append("[build] provenance success=false")

    if build_time is None:
        errors.append("[timestamps] build time missing from build.json and provenance.json")
    verify_git = verify.get("git_head") if isinstance(verify, dict) else None
    build_git = None
    if isinstance(build_json, dict):
        build_git = build_json.get("git_head") or build_json.get("source_revision")
        nested = build_json.get("provenance")
        if not build_git and isinstance(nested, dict):
            build_git = nested.get("source_revision")
    if isinstance(provenance, dict):
        if not build_git:
            build_git = provenance.get("git_head") or provenance.get("source_revision")
        source = provenance.get("source")
        if not build_git and isinstance(source, dict):
            build_git = source.get("revision")

    if build_time is not None:
        result["timestamps"]["build"] = build_time.isoformat()
    if build_target is not None and build_target != target_platform:
        errors.append(f"[build] target {build_target!r} != spec target_platform {target_platform!r}")
    if build_target is None:
        errors.append("[build] no build target recorded in build.json/provenance")
    if build_artifact is not None:
        if not isinstance(build_artifact, str) or not same_artifact(build_artifact, artifact_rel):
            errors.append(f"[artifact] build declares {build_artifact!r} != spec artifact {artifact_rel!r}")

    artifact_path = game / artifact_rel
    try:
        contained = game.resolve() in artifact_path.resolve().parents
    except OSError:
        contained = False
    if not contained:
        errors.append(f"[artifact] {artifact_rel} escapes the game directory")
    elif artifact_path.is_symlink():
        errors.append(f"[artifact] {artifact_rel} is a symlink")
    elif not artifact_path.is_file():
        errors.append(f"[artifact] missing build artifact {artifact_rel}")
    else:
        actual_hash = sha256_file(artifact_path)
        actual_bytes = artifact_path.stat().st_size
        if actual_bytes <= 0:
            errors.append(f"[artifact] {artifact_rel} is empty")
        else:
            try:
                magic = artifact_path.read_bytes()[:4]
            except OSError as exc:
                magic = b""
                errors.append(f"[artifact] cannot read {artifact_rel}: {exc}")
            if magic != b"\x7fELF":
                errors.append(f"[artifact] {artifact_rel} is not a Linux ELF binary")
        declared_paths: list[str] = []
        declared_hashes: list[str] = []
        declared_sizes: list[int] = []
        if isinstance(artifact_meta, dict):
            declared_paths.append(artifact_meta.get("relative_path") or artifact_meta.get("path") or artifact_meta.get("artifact"))
            declared_hashes.append(artifact_meta.get("sha256") or artifact_meta.get("artifact_sha256"))
            size_value = artifact_meta.get("bytes") or artifact_meta.get("size")
            if isinstance(size_value, int) and not isinstance(size_value, bool):
                declared_sizes.append(size_value)
        if isinstance(provenance, dict):
            declared_hashes.append(provenance.get("artifact_sha256") or provenance.get("sha256"))
        if isinstance(build_artifact, str):
            declared_paths.append(build_artifact)
        if isinstance(build_sha, str):
            declared_hashes.append(build_sha)
        if isinstance(build_size, int) and not isinstance(build_size, bool):
            declared_sizes.append(build_size)
        declared_paths = [value for value in declared_paths if isinstance(value, str) and value]
        declared_hashes = [value for value in declared_hashes if isinstance(value, str) and value]
        for declared_path in declared_paths:
            if not same_artifact(declared_path, artifact_rel):
                errors.append(f"[artifact] declared path {declared_path!r} != spec artifact {artifact_rel!r}")
        for declared_size in declared_sizes:
            if declared_size != actual_bytes:
                errors.append(f"[artifact] declared size {declared_size} != actual {actual_bytes}")
        if not declared_hashes:
            errors.append("[artifact] provenance/artifact.json/build.json declares no sha256")
        for declared_hash in declared_hashes:
            if declared_hash != actual_hash:
                errors.append(f"[artifact] declared sha256 {declared_hash} != actual {actual_hash}")
        result["artifact"] = {"path": artifact_rel, "sha256": actual_hash, "bytes": actual_bytes}
        result["build"] = {
            "target": build_target,
            "sha256": actual_hash,
            "bytes": actual_bytes,
        }

    # ---- play: six native player captures + 20 s clip --------------------
    play = load_object(evidence / "play" / "play.json", "play", errors)
    captures_doc = load_object(evidence / "play" / "captures.json", "captures", errors)
    live = load_object(evidence / "play" / "live.json", "play", errors)
    play_runprobe = load_object(evidence / "play" / "runprobe.json", "play", errors)
    play_start = None
    play_nonce = None
    play_run_id = None
    if play is not None:
        passed = play.get("passed") if "passed" in play else play.get("ok")
        if passed is not True:
            errors.append("[play] play.json must report passed=true")
        if play.get("failure") is not None:
            errors.append(f"[play] play.json records failure {play.get('failure')!r}")
        exit_code = play.get("exit_code")
        if exit_code is not None and exit_code != 0:
            errors.append(f"[play] play.json exit_code {exit_code!r}, expected 0")
        play_start = time_from(
            play,
            ("started_at_utc", "started_at", "start", "timestamp"),
            "play/play.json",
            errors,
        )
        observe(play_start, "play")
        play_end = time_from(
            play,
            ("finished_at_utc", "finished_at", "end"),
            "play/play.json",
            errors,
            required=False,
        )
        observe(play_end, "play end")
        if play_start and play_end and play_start > play_end:
            errors.append("[timestamps] play starts after it finishes")
        if play_start and build_time and play_start < build_time:
            errors.append("[timestamps] play started before the build finished")
        player = play.get("player") if isinstance(play.get("player"), dict) else {}
        play_nonce = player.get("nonce") or play.get("nonce")
        play_run_id = player.get("run_id") or play.get("run_id")
        if not isinstance(play_nonce, str) or len(play_nonce.strip()) < 8:
            errors.append("[nonce] play.json player nonce is empty or too short")
        else:
            result["nonces"]["play"] = play_nonce
        if not isinstance(play_run_id, str) or len(play_run_id.strip()) < 8:
            errors.append("[play] play.json player run_id is empty or too short")
        native_block = play.get("native") if isinstance(play.get("native"), dict) else {}
        if native_block:
            if native_block.get("required_width") != four[0] or native_block.get("required_height") != four[1]:
                errors.append("[resolution] play.json native block is not 1920x1080")
            if native_block.get("fullscreen") is True:
                errors.append("[editor] play.json says fullscreen=true, expected a windowed native player")
        probe_block = play.get("probe") if isinstance(play.get("probe"), dict) else {}
        if probe_block.get("editor") is True:
            errors.append("[editor] play.json probe.editor=true")
        if probe_block.get("native") is False:
            errors.append("[captures] play.json probe.native=false")
        if play.get("target_fps") is not None and play.get("target_fps") != target_fps:
            errors.append(f"[play] play.json target_fps {play.get('target_fps')!r} != spec {target_fps}")
    if live is not None:
        if live.get("passed") is not True:
            errors.append("[play] live.json must report passed=true")
        if live.get("failure") is not None:
            errors.append(f"[play] live.json records failure {live.get('failure')!r}")
        editor = live.get("editor")
        editor_gui = editor is True or (isinstance(editor, dict) and editor.get("gui") is True)
        if not editor_gui:
            errors.append("[play] live.json must record a live GUI Editor (editor=true or editor.gui=true)")
    if play_runprobe is not None:
        probe, _ = extract_probe(play_runprobe)
        width, height, _ = resolution_of(probe)
        if probe.get("editor") is not False:
            errors.append("[editor] play/runprobe.json editor must be false (player run)")
        if (width, height) != four:
            errors.append(f"[resolution] play/runprobe.json resolution {width}x{height} != 1920x1080")
        probe_nonce = probe.get("nonce")
        if not isinstance(probe_nonce, str) or not probe_nonce.strip():
            errors.append("[nonce] play/runprobe.json nonce is empty")
        elif play_nonce and probe_nonce != play_nonce:
            errors.append("[nonce] play/runprobe.json nonce does not match play.json (stale)")
        if probe.get("nonce_present") is not True:
            errors.append("[nonce] play/runprobe.json nonce_present is not true")
        if probe.get("final") is not True:
            errors.append("[play] play/runprobe.json probe is not final")
        entries = integer(probe.get("play_entries"))
        if entries is None or entries < 1:
            errors.append(f"[play] play/runprobe.json play_entries {probe.get('play_entries')!r}, expected >= 1")
        if not isinstance(play_run_id, str) or probe.get("run_id") != play_run_id:
            errors.append(
                f"[play] play/runprobe.json run_id {probe.get('run_id')!r} != play.json {play_run_id!r}"
            )
        if probe.get("batch_mode") is True:
            errors.append("[editor] play/runprobe.json batch_mode=true")

    if captures_doc is not None:
        capture_error_start = len(errors)
        capture_hashes: list[str] = []
        passed = captures_doc.get("passed")
        if passed is False:
            errors.append("[captures] captures.json reports passed=false")
        if passed is None and not captures_doc.get("captures"):
            errors.append("[captures] captures.json has no captures and no pass flag")
        if captures_doc.get("editor") is True:
            errors.append("[editor] captures.json editor=true; only a standalone player may capture")
        if captures_doc.get("upscaled") is True:
            errors.append("[upscaled] captures.json declares upscaled=true")
        if captures_doc.get("native") is False:
            errors.append("[captures] captures.json declares native=false")
        required_block = captures_doc.get("required") if isinstance(captures_doc.get("required"), dict) else {}
        if required_block:
            if required_block.get("width") != four[0] or required_block.get("height") != four[1]:
                errors.append("[resolution] captures.json required resolution is not 1920x1080")
            required_states = required_block.get("states")
            if isinstance(required_states, list) and set(required_states) != set(CAPTURE_STATES):
                errors.append("[captures] captures.json required states differ from the six-state set")
        top_resolution = captures_doc.get("resolution")
        top_editor = captures_doc.get("editor")
        top_native = captures_doc.get("native")

        raw_entries = captures_doc.get("captures")
        entries: list[dict] = []
        if isinstance(raw_entries, list):
            for entry in raw_entries:
                if not isinstance(entry, dict):
                    errors.append("[captures] capture entry must be an object")
                    continue
                entries.append(entry)
        elif isinstance(raw_entries, dict):
            for state, value in raw_entries.items():
                if isinstance(value, dict):
                    entries.append({"state": state, **value})
        if not entries:
            errors.append("[captures] captures list is empty")

        by_state: dict[str, dict] = {}
        for entry in entries:
            state = entry.get("state") or entry.get("id") or entry.get("name")
            if not isinstance(state, str) or not state:
                errors.append("[captures] entry has no state")
                continue
            if state in by_state:
                errors.append(f"[captures] duplicate capture state {state}")
            by_state[state] = entry
        missing_states = [state for state in CAPTURE_STATES if state not in by_state]
        extra_states = sorted(set(by_state) - set(CAPTURE_STATES))
        if missing_states:
            errors.append(f"[captures] missing states: {', '.join(missing_states)}")
        if extra_states:
            errors.append(f"[captures] unexpected states: {', '.join(extra_states)}")

        explicit_player = False
        for state in CAPTURE_STATES:
            entry = by_state.get(state)
            if entry is None:
                continue
            if entry.get("present") is False:
                errors.append(f"[captures] capture {state} is not present")
            if entry.get("valid") is False:
                errors.append(f"[captures] capture {state} is not valid")
            if entry.get("editor") is True:
                errors.append(f"[editor] capture {state} is an Editor capture")
                continue
            if entry.get("upscaled") is True:
                errors.append(f"[upscaled] capture {state} is upscaled")
            if entry.get("native") is False:
                errors.append(f"[captures] capture {state} declares native=false")
            if entry.get("editor") is False and entry.get("native") is True:
                explicit_player = True
            source = entry.get("source")
            if isinstance(source, str) and any(word in source.lower() for word in ("editor", "game_view", "upscale")):
                errors.append(f"[upscaled] capture {state} source {source!r} is not a standalone player")
            width = entry.get("width")
            height = entry.get("height")
            entry_resolution = entry.get("resolution")
            if isinstance(entry_resolution, dict):
                width = entry_resolution.get("width", width)
                height = entry_resolution.get("height", height)
            if isinstance(top_resolution, dict):
                width = width if width is not None else top_resolution.get("width")
                height = height if height is not None else top_resolution.get("height")
            if width is not None and height is not None and (width, height) != four:
                errors.append(f"[resolution] capture {state} metadata {width}x{height} != 1920x1080")
            declared_hash = entry.get("sha256") or entry.get("hash")
            if not isinstance(declared_hash, str) or not declared_hash:
                errors.append(f"[captures] capture {state} has no sha256")
            file_value = entry.get("file") or entry.get("path") or entry.get("image") or entry.get("png")
            if not isinstance(file_value, str) or not file_value:
                errors.append(f"[captures] capture {state} has no file path")
                continue
            image = resolve_under(
                game,
                [
                    evidence / "play" / file_value,
                    evidence / file_value,
                    game / file_value,
                ],
                f"captures {state}",
                errors,
            )
            if image is None:
                continue
            size = png_size(image)
            if size is None:
                errors.append(f"[captures] {state} is not a valid PNG: {image}")
                continue
            if size != four:
                errors.append(f"[resolution] capture {state} PNG is {size[0]}x{size[1]} != 1920x1080")
            actual = sha256_file(image)
            capture_hashes.append(actual)
            if isinstance(declared_hash, str) and declared_hash and actual != declared_hash:
                errors.append(f"[captures] {state} sha256 {actual} != declared {declared_hash}")
        checks = captures_doc.get("checks") if isinstance(captures_doc.get("checks"), dict) else {}
        if checks.get("no_duplicates") is False:
            errors.append("[captures] captures.json checks.no_duplicates=false")
        duplicate_groups = checks.get("duplicate_groups")
        if isinstance(duplicate_groups, list) and duplicate_groups:
            errors.append(f"[captures] captures.json reports {len(duplicate_groups)} duplicate group(s)")
        if not missing_states and not extra_states and len(capture_hashes) != 6:
            errors.append(f"[captures] expected 6 capture hashes, got {len(capture_hashes)}")
        if len(capture_hashes) == 6 and len(set(capture_hashes)) != 6:
            errors.append("[captures] duplicate capture images; six distinct sha256 values required")
        if not missing_states and not extra_states:
            result["states"] = CAPTURE_STATES
        result["captures"] = len(by_state)
        player_bound = explicit_player
        if play is not None:
            if probe_block.get("native") is True:
                player_bound = True
            if native_block and native_block.get("fullscreen") is False:
                player_bound = True
        if play_runprobe is not None:
            probe, _ = extract_probe(play_runprobe)
            if probe.get("editor") is False and resolution_of(probe)[:2] == four:
                player_bound = True
        if not player_bound:
            errors.append("[editor] capture set is not bound to a standalone player probe")
        clip_block = captures_doc.get("clip") if isinstance(captures_doc.get("clip"), dict) else {}
        if clip_block.get("valid") is False:
            errors.append("[clip] captures.json clip is not valid")
        clip_duration_claim = clip_block.get("duration_seconds")
        if isinstance(clip_duration_claim, (int, float)) and not isinstance(clip_duration_claim, bool):
            if clip_duration_claim < MIN_CLIP_SECONDS:
                errors.append(f"[clip] captures.json duration {clip_duration_claim:.2f}s < {MIN_CLIP_SECONDS:.0f}s")
        capture_problems = [
            message
            for message in errors[capture_error_start:]
            if message.startswith(("[captures]", "[editor]", "[upscaled]", "[resolution]"))
        ]
        captures_ok = bool(
            not missing_states
            and not extra_states
            and len(capture_hashes) == 6
            and len(set(capture_hashes)) == 6
            and player_bound
            and not capture_problems
        )
        result["captures_native"] = captures_ok

    clip = resolve_under(game, [evidence / "play" / "clip.mp4"], "clip", errors)
    if clip is not None:
        if clip.stat().st_size <= 0:
            errors.append("[clip] clip.mp4 is empty")
        duration = clip_duration(clip)
        if duration is None:
            errors.append("[clip] cannot determine clip duration")
        elif duration < MIN_CLIP_SECONDS:
            errors.append(f"[clip] duration {duration:.2f}s < {MIN_CLIP_SECONDS:.0f}s")
        if play_start:
            result["play"] = {"started_at_utc": play_start.isoformat(), "clip_seconds": duration}
        else:
            result["play"] = {"clip_seconds": duration}

    # ---- smoke: three 60 s player runs, median p95 ------------------------
    smoke = load_object(evidence / "smoke" / "smoke.json", "smoke", errors)
    p95_values: list[float] = []
    nonces: list[str] = []
    run_ids: set[str] = set()
    run_times: list[datetime | None] = []
    expected_frames = target_fps * 60
    for index in (1, 2, 3):
        run = load_object(evidence / "smoke" / f"run{index}.json", "smoke", errors)
        meta = load_object(evidence / "smoke" / f"run{index}.meta.json", "smoke", errors)
        if run is None:
            continue
        probe, run_doc = extract_probe(run)
        run_nonce = (meta or {}).get("nonce") or run_doc.get("nonce") or probe.get("nonce")
        if not isinstance(run_nonce, str) or len(run_nonce.strip()) < 8:
            errors.append(f"[nonce] smoke run{index} nonce is empty or too short")
        else:
            nonces.append(run_nonce)
            if meta is not None and meta.get("nonce") != probe.get("nonce"):
                errors.append(f"[nonce] smoke run{index} meta nonce does not match probe (stale)")
        run_id = run_doc.get("run_id") or probe.get("run_id")
        if not isinstance(run_id, str) or len(run_id.strip()) < 8:
            errors.append(f"[smoke] run{index} run_id is empty or too short")
        elif run_id in run_ids:
            errors.append(f"[smoke] run{index} run_id {run_id!r} is duplicated")
        else:
            run_ids.add(run_id)
        if meta is not None:
            if meta.get("run_id") != probe.get("run_id"):
                errors.append(f"[smoke] run{index} meta run_id does not match probe")
            if meta.get("probe_sha256") and meta.get("probe_sha256") != sha256_file(evidence / "smoke" / f"run{index}.json"):
                errors.append(f"[smoke] run{index} probe sha256 does not match meta")
            if meta.get("autostart") is not False:
                errors.append(f"[smoke] run{index} autostart must be false for acceptance")
            if meta.get("input_method") != "xtest-space":
                errors.append(f"[smoke] run{index} input_method {meta.get('input_method')!r}, expected xtest-space")
            if meta.get("focus_ok") is not True:
                errors.append(f"[smoke] run{index} focus_ok is not true")
            if meta.get("input_sent") is not True:
                errors.append(f"[smoke] run{index} input_sent is not true")
        started = time_from(
            probe,
            ("started_at_utc", "started_at", "start", "timestamp"),
            f"smoke/run{index}.json",
            errors,
        )
        run_times.append(started)
        observe(started, f"smoke run{index}")
        launch = time_from(
            meta or {},
            ("launch_utc", "launch"),
            f"smoke/run{index}.meta.json",
            errors,
            required=False,
        ) if meta is not None else None
        if started and launch and started < launch - timedelta(seconds=2):
            errors.append(f"[timestamps] smoke run{index} probe started before its player launch")
        if started and build_time and started < build_time:
            errors.append(f"[timestamps] smoke run{index} started before the build finished")
        if started and index > 1 and run_times[index - 2] and started < run_times[index - 2]:
            errors.append(f"[timestamps] smoke run{index} starts before run{index - 1}")

        if probe.get("editor") is not False:
            errors.append(f"[editor] smoke run{index} editor must be false (player run)")
        if probe.get("batch_mode") is True:
            errors.append(f"[editor] smoke run{index} batch_mode=true is not a normal player run")
        width, height, _ = resolution_of(probe)
        if (width, height) != four:
            errors.append(f"[resolution] smoke run{index} resolution {width}x{height} != 1920x1080")
        if probe.get("nonce_present") is not True:
            errors.append(f"[nonce] smoke run{index} nonce_present is not true")
        if probe.get("final") is not True:
            errors.append(f"[smoke] smoke run{index} probe is not final")
        if probe.get("play_entries") != 1:
            errors.append(f"[smoke] smoke run{index} play_entries {probe.get('play_entries')!r}, expected exactly 1")
        if probe.get("run_serial") != 1:
            errors.append(f"[smoke] smoke run{index} run_serial {probe.get('run_serial')!r}, expected 1")
        transitions = probe.get("state_transitions")
        if isinstance(transitions, list):
            playing = 0
            for transition in transitions:
                if isinstance(transition, dict) and str(transition.get("to", "")).lower() in ("play", "playing"):
                    playing += 1
            if playing != 1:
                errors.append(f"[smoke] smoke run{index} has {playing} transitions into Play, expected 1")
        else:
            errors.append(f"[smoke] smoke run{index} has no state_transitions")

        stats = stats_of(probe)
        samples = integer(stats.get("samples"))
        if samples is None or samples <= 0:
            errors.append(f"[zero-samples] smoke run{index} samples {stats.get('samples')!r} must be > 0")
        dropped = integer(stats.get("samples_dropped"))
        if dropped != 0:
            errors.append(f"[smoke] smoke run{index} samples_dropped {stats.get('samples_dropped')!r}, expected 0")
        frames = integer(stats.get("play_frames"))
        total_frames = integer(stats.get("frames"))
        if frames is None or frames < expected_frames:
            errors.append(f"[short-play] smoke run{index} play_frames {stats.get('play_frames')!r} < {expected_frames}")
        if total_frames is None or total_frames < expected_frames:
            errors.append(f"[short-play] smoke run{index} frames {stats.get('frames')!r} < {expected_frames}")
        if samples is not None and frames is not None and samples < frames - 2:
            errors.append(f"[smoke] smoke run{index} samples {samples} < play_frames {frames} - 2")
        seconds = number(stats.get("play_seconds"))
        if seconds is None or seconds < PLAY_SECONDS_FLOOR:
            errors.append(f"[short-play] smoke run{index} play_seconds {stats.get('play_seconds')!r} < {PLAY_SECONDS_FLOOR}")
        p95 = number(stats.get("p95_ms"))
        if p95 is None or p95 <= 0:
            errors.append(f"[p95] smoke run{index} p95_ms {stats.get('p95_ms')!r} must be > 0")
        elif p95 > 1000:
            errors.append(f"[p95] smoke run{index} p95_ms {p95:.2f} is implausible")
        else:
            p95_values.append(p95)
        if frames is not None and seconds is not None and seconds > 0:
            sustained = frames / seconds
            if sustained < target_fps * 0.9:
                errors.append(
                    f"[short-play] smoke run{index} sustained fps {sustained:.2f} < {target_fps * 0.9:.2f}"
                )
        result["smoke_runs"] += 1

    if len(nonces) == 3 and len(set(nonces)) != 3:
        errors.append("[nonce] smoke nonces are not fresh/unique across the three runs (reuse)")
    if len(p95_values) == 3:
        median = statistics.median(p95_values)
        result["median_p95_ms"] = median
        if median > threshold:
            errors.append(f"[p95] median-of-3 p95 {median:.2f} ms > {threshold} ms at {target_fps} fps")
        if smoke is not None:
            status = smoke.get("status")
            if status is not None and status not in ("pass", "passed", "success"):
                errors.append(f"[smoke] smoke.json status {status!r}")
            if smoke.get("ok") is False or smoke.get("passed") is False:
                errors.append("[smoke] smoke.json reports failure")
            failures = smoke.get("failures")
            if isinstance(failures, list) and failures:
                errors.append(f"[smoke] smoke.json reports {len(failures)} failures")
            claimed = smoke.get("p95_median_ms") if "p95_median_ms" in smoke else smoke.get("median_p95_ms")
            if isinstance(claimed, (int, float)) and not isinstance(claimed, bool):
                if abs(float(claimed) - median) > 0.01:
                    errors.append(f"[smoke] smoke.json median p95 {claimed} != recomputed {median}")
            claimed_values = smoke.get("p95_values_ms")
            if isinstance(claimed_values, list) and len(claimed_values) == 3:
                for index, claimed_value in enumerate(claimed_values):
                    value = number(claimed_value)
                    if value is None or abs(value - p95_values[index]) > 0.01:
                        errors.append(f"[smoke] smoke.json p95_values_ms[{index}] does not match run{index + 1}")
            declared_threshold = smoke.get("threshold_ms")
            thresholds = smoke.get("thresholds") if isinstance(smoke.get("thresholds"), dict) else {}
            if declared_threshold is None:
                declared_threshold = thresholds.get("max_p95_ms")
            if isinstance(declared_threshold, (int, float)) and not isinstance(declared_threshold, bool):
                if abs(float(declared_threshold) - threshold) > 0.05 + 1e-9:
                    errors.append(
                        f"[smoke] smoke.json threshold {declared_threshold} outside "
                        f"0.05 ms rounding tolerance of {threshold}"
                    )
            if thresholds:
                if thresholds.get("runs") is not None and thresholds.get("runs") != 3:
                    errors.append("[smoke] smoke.json thresholds.runs != 3")
                if thresholds.get("min_frames") is not None and thresholds.get("min_frames") != expected_frames:
                    errors.append("[smoke] smoke.json thresholds.min_frames != expected")
            declared_fps = smoke.get("target_fps")
            if declared_fps is not None and declared_fps != target_fps:
                errors.append(f"[smoke] smoke.json target_fps {declared_fps!r} != spec {target_fps}")
            declared_spec = smoke.get("spec_sha256")
            if isinstance(declared_spec, str) and declared_spec != sha256_file(spec_path):
                errors.append("[smoke] smoke.json spec_sha256 does not match --spec")
            declared_nonce = smoke.get("nonce")
            if declared_nonce is not None and (not isinstance(declared_nonce, str) or not declared_nonce.strip()):
                errors.append("[nonce] smoke.json nonce is empty")
    elif smoke is not None:
        errors.append(f"[smoke] expected 3 p95 samples, got {len(p95_values)}")

    if run_times and play_start and run_times[0] and run_times[0] < play_start:
        errors.append("[timestamps] smoke run1 starts before play")

    if nonces:
        result["nonces"]["smoke"] = nonces
    if result["nonces"].get("verify"):
        result["nonce"] = result["nonces"]["verify"]
    elif result["nonces"].get("play"):
        result["nonce"] = result["nonces"]["play"]
    elif nonces:
        result["nonce"] = nonces[0]

    latest_observed = max((value for _, value in observed_times if value is not None), default=None)
    verify_is_stale = bool(
        verify_end and latest_observed and latest_observed > verify_end + timedelta(seconds=120)
    )
    if verify_is_stale:
        warnings.append(
            "[verify-meta] window predates stage evidence; stale meta ignored for window/exit status"
        )
        result["verify_identity"]["stale"] = True
        verify_start = verify_end = None
    if verify is not None and not verify_is_stale:
        verify_exit_codes(verify, errors)
    if verify is not None and not verify_is_stale:
        if isinstance(verify_git, str) and verify_git and isinstance(build_git, str) and build_git:
            if verify_git != build_git:
                errors.append(f"[git] verify git_head {verify_git} != build revision {build_git}")
        elif isinstance(verify_git, str) and verify_git:
            warnings.append("[git] verify git_head present but build/provenance source revision absent")
        elif isinstance(build_git, str) and build_git:
            warnings.append("[git] build source revision present but verify-meta git_head absent")
        else:
            warnings.append("[git] verify and build revisions absent; revision binding skipped")
    elif verify_is_stale:
        if isinstance(verify_git, str) and verify_git:
            warnings.append("[git] stale verify-meta git_head ignored")
    elif isinstance(build_git, str) and build_git:
        warnings.append("[git] build source revision present but verify-meta git_head absent")
    if verify_start and verify_end:
        for label, value in observed_times:
            if value is None:
                continue
            if value < verify_start - timedelta(seconds=120):
                errors.append(f"[timestamps] {label} {value.isoformat()} is before the verify window")
            if value > verify_end + timedelta(seconds=120):
                errors.append(f"[timestamps] {label} {value.isoformat()} is after the verify window")

    result["timestamps"] = {
        **result["timestamps"],
        "verify_start": verify_start.isoformat() if verify_start else None,
        "verify_end": verify_end.isoformat() if verify_end else None,
        **result["timestamps"],
        "test_editmode_start": edit_start.isoformat() if edit_start else None,
        "test_editmode_end": edit_end.isoformat() if edit_end else None,
        "test_playmode_start": xml_play_start.isoformat() if xml_play_start else None,
        "test_playmode_end": xml_play_end.isoformat() if xml_play_end else None,
        "build": build_time.isoformat() if build_time else None,
        "play": play_start.isoformat() if play_start else None,
        "smoke_start": run_times[0].isoformat() if run_times and run_times[0] else None,
        "smoke_end": run_times[-1].isoformat() if run_times and run_times[-1] else None,
    }
    result["smoke"] = {
        "runs": result["smoke_runs"],
        "median_p95_ms": result["median_p95_ms"],
        "threshold_ms": result["threshold_ms"],
    }

    result["ok"] = not errors
    return result


def write_aggregate(evidence: Path, result: dict) -> list[str]:
    errors: list[str] = []
    capture_native = bool(result.get("captures_native"))
    aggregate = {
        "schema": 1,
        "generated_by": "scripts/check_evidence.py",
        "phase": "2.2",
        "synthetic": bool(result.get("allow_synthetic")),
        "status": "PASS" if result["ok"] else "FAIL",
        "game": str(result.get("game") or ""),
        "verify_run_id": result.get("verify_run_id"),
        "verify_identity": result.get("verify_identity"),
        "nonces": result.get("nonces"),
        "target_fps": result.get("target_fps"),
        "target_platform": result.get("target_platform"),
        "artifact": result.get("artifact"),
        "build": result.get("build"),
        "play": result.get("play"),
        "smoke": result.get("smoke"),
        "median_p95_ms": result.get("median_p95_ms"),
        "threshold_ms": result.get("threshold_ms"),
        "captures": {
            "count": result.get("captures") or 0,
            "states": result.get("states") or [],
            "native": capture_native,
            "resolution": "1920x1080" if capture_native else None,
        },
        "test_counts": result.get("test_counts"),
        "ac_trace": result.get("ac_trace"),
        "timestamps": result.get("timestamps"),
        "errors": result.get("errors", []),
        "warnings": result.get("warnings", []),
    }
    output = evidence / "evidence.json"
    try:
        temporary = output.with_suffix(".json.tmp")
        temporary.write_text(json.dumps(aggregate, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        temporary.replace(output)
    except OSError as exc:
        errors.append(f"[aggregate] cannot write {output}: {exc}")
    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description="Phase 2.2 evidence layout and integrity checker.")
    parser.add_argument("--game", required=True, type=Path)
    parser.add_argument("--spec", required=True, type=Path)
    parser.add_argument("--evidence", required=True, type=Path)
    parser.add_argument("--no-write", action="store_true", help="do not write evidence/evidence.json")
    parser.add_argument(
        "--allow-synthetic",
        action="store_true",
        help="allow JSON marked \"synthetic\": true (checker self-tests only)",
    )
    args = parser.parse_args()

    try:
        result = evaluate(args.game, args.spec, args.evidence, allow_synthetic=args.allow_synthetic)
    except (OSError, UnicodeDecodeError, ValueError) as exc:
        print(f"check_evidence: FAIL [io] {exc}")
        return 2

    result["game"] = str(args.game)
    if not args.no_write and args.evidence.is_dir():
        result["errors"].extend(write_aggregate(args.evidence, result))
        result["ok"] = not result["errors"]

    if result["ok"]:
        for warning in result["warnings"]:
            print(f"check_evidence: NOTE {warning}")
        identity = result.get("verify_run_id") or result.get("verify_identity", {}).get("slug") or "verify"
        median = result.get("median_p95_ms")
        median_text = f"{median:.2f}" if isinstance(median, float) else "n/a"
        artifact_text = (result.get("artifact") or {}).get("sha256", "n/a")
        captures = result.get("captures")
        print(
            "check_evidence: OK "
            f"verify={identity} tests=edit:{result['test_counts'].get('editmode')}/"
            f"play:{result['test_counts'].get('playmode')} smoke={result['smoke_runs']} "
            f"median_p95={median_text}ms<={result['threshold_ms']} "
            f"captures={captures} artifact_sha256={artifact_text}"
        )
        return 0

    print("check_evidence: FAIL")
    for message in result["errors"]:
        print(f"  {message}")
    return 1


if __name__ == "__main__":
    sys.exit(main())
