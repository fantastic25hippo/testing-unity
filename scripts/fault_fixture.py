#!/usr/bin/env python3
"""Build the synthetic, clearly-labelled fixture used only to prove fault attribution.

This is NOT a game and NOT acceptance evidence. It creates a disposable mini-repo
with a byte-identical scaffold copy, a 7-AC spec that carries the Phase 2.2 field
set, and internally consistent evidence in the shared layout:

  verify-meta.json + tests/{editmode,playmode}.xml + tests.json + logs
  build/{build.json,build.log,build-response.json,provenance.json,artifact.json}
  play/{play.json,captures.json,live.json,runprobe.json,clip.mp4,captures/*.png}
  smoke/run{1,2,3}.json + run{1,2,3}.meta.json + smoke.json

The built artifact is a tiny local ELF stub (compiled with gcc, or /bin/true as a
fallback), never a Unity player. "fault_accept.sh --selftest" and the post-merge
8/8 run seed one mutation into a fresh copy of this baseline.

No Unity and no network are used; ffmpeg renders the 20 s clip locally.
"""
import argparse
import datetime
import hashlib
import json
import pathlib
import shutil
import struct
import subprocess
import sys
import zlib

# D's checker uses this exact required-state set; the filenames are the same six.
CAPTURES = ["title", "play", "win", "lose", "restart_play", "restart"]
CAPTURE_COLORS = [
    ((18, 20, 24), (235, 235, 235)),
    ((30, 80, 140), (230, 190, 60)),
    ((60, 160, 80), (245, 245, 245)),
    ((160, 40, 50), (245, 230, 120)),
    ((180, 140, 40), (30, 30, 30)),
    ((90, 70, 160), (240, 240, 240)),
]
AC_CASES = [
    ("AC1", "AC1_SceneBootContract"),
    ("AC2", "AC2_StartEntersPlayingOnce"),
    ("AC3", "AC3_MoveInputChangesPlayerPosition"),
    ("AC4", "AC4_HazardContactCostsHearts"),
    ("AC5", "AC5_ZeroHeartsLoses"),
    ("AC6", "AC6_AllCellsWin"),
    ("AC7", "AC7_RestartResetsTheRun"),
]
EDIT_CASES = [
    ("C1", "C1_InputHandlerIsInputSystemOnly"),
    ("C2", "C2_UrpUsesThe2DRenderer"),
    ("C3", "C3_MainSceneIsInTheBuild"),
    ("C4", "C4_ActiveTargetIsStandaloneLinux64"),
    ("C5", "C5_NativeResolutionIs1920x1080Windowed"),
]
IGNORE_DIRS = ("Library", "Builds", "Logs", "Temp", "UserSettings", "obj", ".git", "__pycache__")
IGNORE_FILES = ("*.pyc",)


def write_json(path, doc):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(doc, indent=2) + "\n")


def write_text(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)


def sha256_file(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def utc_now():
    return datetime.datetime.now(datetime.timezone.utc)


def iso(value):
    return value.strftime("%Y-%m-%dT%H:%M:%SZ")


def nunit_time(value):
    return value.strftime("%Y-%m-%d %H:%M:%SZ")


def copy_tree(src, dst):
    shutil.copytree(src, dst, ignore=shutil.ignore_patterns(*IGNORE_DIRS, *IGNORE_FILES))


def write_png(path, width, height, base, accent, index):
    """Write a native-size PNG without third-party dependencies."""
    band_y0 = int(height * (0.18 + 0.02 * index))
    band_y1 = min(height, band_y0 + int(height * 0.16))
    stripe_x0 = int(width * (0.12 + 0.1 * index))
    stripe_x1 = min(width, stripe_x0 + int(width * 0.18))
    base_row = bytes(base) * width
    accent_row = bytes(accent) * width
    raw = bytearray()
    for y in range(height):
        raw.append(0)  # filter type 0
        if band_y0 <= y < band_y1:
            raw.extend(accent_row)
            continue
        if index % 2 == 0:
            row = bytearray(base_row)
            for x in range(stripe_x0, stripe_x1):
                row[x * 3:(x + 1) * 3] = bytes(accent)
            raw.extend(row)
        else:
            raw.extend(base_row)
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)

    def chunk(tag, data):
        return (struct.pack(">I", len(data)) + tag + data +
                struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))

    png = (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) +
           chunk(b"IDAT", zlib.compress(bytes(raw), 6)) + chunk(b"IEND", b""))
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(png)


def write_nunit(path, suite, fixture_name, classname, cases, start, end):
    count = len(cases)
    lines = [
        '<?xml version="1.0" encoding="utf-8"?>',
        '<test-run id="1" testcasecount="{}" result="Passed" total="{}" passed="{}" failed="0" '
        'inconclusive="0" skipped="0" start-time="{}" end-time="{}">'.format(
            count, count, count, nunit_time(start), nunit_time(end)),
        '  <test-suite type="TestSuite" name="Scaffold" fullname="Scaffold" result="Passed" '
        'testcasecount="{}" total="{}" passed="{}" failed="0">'.format(count, count, count),
        '    <test-suite type="TestSuite" name="{}" fullname="Scaffold.{}" result="Passed" '
        'testcasecount="{}" total="{}" passed="{}" failed="0">'.format(suite, suite, count, count, count),
        '      <test-suite type="TestFixture" name="{}" fullname="{}" classname="{}" result="Passed" '
        'testcasecount="{}" total="{}" passed="{}" failed="0">'.format(
            fixture_name, classname, classname, count, count, count),
    ]
    for index, (ac, method) in enumerate(cases):
        lines.append(
            '        <test-case id="{}" name="{}" fullname="{}.{}" methodname="{}" classname="{}" '
            'result="Passed" duration="0.010" asserts="0" />'.format(
                1000 + index, method, classname, method, method, classname))
    lines += [
        '      </test-suite>',
        '    </test-suite>',
        '  </test-suite>',
        '</test-run>',
    ]
    write_text(path, "\n".join(lines) + "\n")


def default_spec(base, slug):
    if base is None:
        base = {
            "slug": slug,
            "title": "Synthetic fault fixture",
            "fantasy": "checker self-test only; not a game brief",
            "core_verb": "none",
            "controls": {"move": "WASD or arrow keys", "start": "Space or Enter", "restart": "R"},
            "goal": "none",
            "hazard": "none",
            "hearts": 3,
            "win": "none",
            "lose": "none",
            "restart": "R",
            "screens": ["title", "play", "result"],
            "art": "none",
            "audio": "none",
            "non_goals": ["no gameplay", "synthetic checker fixture; not acceptance evidence"],
            "acceptance_ids": [ac for ac, _ in AC_CASES],
            "acceptance": [{"id": ac, "check": "synthetic fixture check"} for ac, _ in AC_CASES],
            "done_when": "synthetic fixture",
            "target_fps": 60,
        }
    spec = dict(base)
    spec["slug"] = slug
    spec["title"] = "Synthetic fault fixture (not a game)"
    spec["fantasy"] = "checker self-test only; not a game brief and not acceptance evidence"
    spec["non_goals"] = ["no gameplay", "synthetic checker fixture; not acceptance evidence"]
    spec["target_fps"] = int(base.get("target_fps", 60) or 60)
    spec["target_platform"] = "StandaloneLinux64"
    spec["artifact"] = "Builds/{}.x86_64".format(slug)
    spec["capture_resolution"] = {"width": 1920, "height": 1080}
    spec["input_mode"] = "InputSystem"
    # The Phase 2.2 spec schema pins this to the standalone build target string.
    spec["acceptance_environment"] = "StandaloneLinux64"
    ids = spec.get("acceptance_ids") or [ac for ac, _ in AC_CASES]
    if list(ids) != [ac for ac, _ in AC_CASES]:
        spec["acceptance_ids"] = [ac for ac, _ in AC_CASES]
    acceptance = spec.get("acceptance")
    if not isinstance(acceptance, list) or len(acceptance) != len(AC_CASES):
        spec["acceptance"] = [{"id": ac, "check": "synthetic fixture check"} for ac, _ in AC_CASES]
    return spec


def make_elf(path):
    """A small local ELF stub; never a Unity player, but a real Linux binary."""
    source = path.parent / ".fixture-artifact.c"
    compiler = shutil.which("gcc") or shutil.which("cc")
    if compiler:
        write_text(source, "int main(void) { return 0; }\n")
        result = subprocess.run([compiler, "-O2", "-o", str(path), str(source)],
                                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        source.unlink(missing_ok=True)
        if result.returncode == 0 and path.read_bytes()[:4] == b"\x7fELF":
            path.chmod(0o755)
            return
    for candidate in ("/bin/true", "/usr/bin/true"):
        if pathlib.Path(candidate).is_file():
            shutil.copy2(candidate, path)
            path.chmod(0o755)
            if path.read_bytes()[:4] == b"\x7fELF":
                return
    raise SystemExit("fault_fixture: could not create a local ELF artifact stub")


def probe_document(slug, run_id, nonce, started, written, p95, play_frames=3660):
    return {
        "schema": 1,
        "run_id": run_id,
        "nonce": nonce,
        "nonce_present": True,
        "started_at_utc": iso(started),
        "written_at_utc": iso(written),
        "final": True,
        "editor": False,
        "batch_mode": False,
        "product": slug,
        "unity_version": "6000.6.12f1",
        "scene": "Main",
        "build_index": 0,
        "resolution": {"width": 1920, "height": 1080, "mode": "Windowed"},
        "stats": {
            "frames": play_frames + 60,
            "play_frames": play_frames,
            "play_seconds": 60.1,
            "fps": 60.8,
            "p50_ms": 15.0,
            "p95_ms": p95,
            "p99_ms": 15.8,
            "mean_ms": 15.1,
            "max_ms": 16.2,
            "samples": play_frames - 1,
            "samples_dropped": 0,
        },
        "state": "Play",
        "play_entries": 1,
        "run_serial": 1,
        "state_transitions": [
            {"from": "Title", "to": "Playing", "frame": 20, "seconds": 0.3, "run_serial": 1}
        ],
        "synthetic": True,
    }


def build_fixture(repo, out, slug):
    repo = pathlib.Path(repo).resolve()
    out = pathlib.Path(out).resolve()
    if out.exists():
        shutil.rmtree(out)
    out.mkdir(parents=True)
    base = utc_now() - datetime.timedelta(minutes=15)

    def at(seconds):
        return base + datetime.timedelta(seconds=seconds)

    t_verify_start = at(0)
    t_edit_start, t_edit_end = at(20), at(40)
    t_play_xml_start, t_play_xml_end = at(60), at(80)
    t_build_start, t_build_end = at(30), at(50)
    t_play_start, t_play_end = at(120), at(300)
    t_smoke_starts = [at(320), at(380), at(440)]
    t_verify_end = at(520)

    game = out / "games" / slug
    spec_path = out / "specs" / (slug + ".json")

    # A byte-identical scaffold copy plus the harness scripts/schemas/template
    # make the fixture self-contained: checkers run from this mini-repo and
    # hash-bind against this scaffold, never the real repo.
    copy_tree(repo / "scaffold", out / "scaffold")
    copy_tree(repo / "scripts", out / "scripts")
    for rel in ("unity/versions.env", "unity/schemas", "unity/templates", "Makefile"):
        src = repo / rel
        if src.is_dir():
            copy_tree(src, out / rel)
        elif src.is_file():
            (out / rel).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, out / rel)
    gitignore = repo / ".gitignore"
    if gitignore.is_file():
        shutil.copy2(gitignore, out / ".gitignore")
    else:
        write_text(out / ".gitignore", "Library/\nBuilds/\nLogs/\nartifacts/\n__pycache__/\n*.pyc\n")

    base_spec = repo / "specs" / (slug + ".json")
    base = None
    if base_spec.is_file():
        base = json.loads(base_spec.read_text())
    spec = default_spec(base, slug)
    write_json(spec_path, spec)

    copy_tree(out / "scaffold", game)
    write_json(game / "spec.json", spec)
    write_json(game / "specs" / (slug + ".json"), spec)

    test_path = game / "Assets/Tests/PlayMode/AcceptanceTests.cs"
    if test_path.exists():
        test_path.chmod(0o644)

    ev = game / "evidence"
    artifact_rel = spec["artifact"]
    artifact = game / artifact_rel
    artifact.parent.mkdir(parents=True, exist_ok=True)
    make_elf(artifact)
    artifact_sha = sha256_file(artifact)
    artifact_size = artifact.stat().st_size

    verify_nonce = "fault-verify-nonce-0001"
    run_verify_id = "fault-fixture-verify"
    spec_sha = sha256_file(spec_path)

    write_json(ev / "verify-meta.json", {
        "schema": "verify-meta/v1",
        "synthetic": True,
        "label": "SYNTHETIC CHECKER FIXTURE ONLY",
        "slug": slug,
        "spec": str(spec_path),
        "spec_sha256": spec_sha,
        "git_head": "synthetic-fixture",
        "run_id": run_verify_id,
        "nonce": verify_nonce,
        "status": "passed",
        "started_at_utc": iso(t_verify_start),
        "finished_at_utc": iso(t_verify_end),
        "exit_codes": {"test": 0, "build": 0, "play": 0, "smoke": 0},
        "target_fps": spec["target_fps"],
        "target_platform": spec["target_platform"],
        "artifact": artifact_rel,
        "artifact_sha256": artifact_sha,
        "capture_resolution": spec["capture_resolution"],
        "input_mode": spec["input_mode"],
        "acceptance_environment": spec["acceptance_environment"],
    })

    write_nunit(ev / "tests/editmode.xml", "EditMode", "ConfigTests",
                "Scaffold.Tests.EditMode.ConfigTests", EDIT_CASES,
                t_edit_start, t_edit_end)
    write_nunit(ev / "tests/playmode.xml", "PlayMode", "AcceptanceTests",
                "Scaffold.Tests.PlayMode.AcceptanceTests", AC_CASES,
                t_play_xml_start, t_play_xml_end)
    write_json(ev / "tests/tests.json", {
        "schema": "tests/v1",
        "synthetic": True,
        "status": "passed",
        "editmode": {"tests": len(EDIT_CASES), "passed": len(EDIT_CASES)},
        "playmode": {"tests": len(AC_CASES), "passed": len(AC_CASES)},
    })
    write_text(ev / "tests/editmode-test.log",
               "Synthetic fixture: EditMode XML is checker self-test data.\n"
               "No Unity run; no compiler diagnostics.\n")
    write_text(ev / "tests/playmode-test.log",
               "Synthetic fixture: PlayMode XML is checker self-test data.\n"
               "No Unity run; no compiler diagnostics.\n")

    build_prov = ev / "build/provenance.json"
    build_log = ev / "build/build.log"
    write_text(build_log, "Synthetic fixture build log.\nBuild Finished, Result: Success.\n")
    write_json(build_prov, {
        "schemaVersion": 1,
        "synthetic": True,
        "outcome": "success",
        "exitCode": 0,
        "editor": {"version": "6000.6.12f1"},
        "batch_mode": True,
        "build": {"target": "StandaloneLinux64", "outputPath": str(artifact)},
        "out": str(artifact),
        "log": str(build_log),
        "artifact_sha256": artifact_sha,
        "sha256": artifact_sha,
        "nonce": verify_nonce,
        "result": "Success",
        "success": True,
        "built_at": iso(t_build_end),
    })
    write_json(ev / "build/build.json", {
        "schema": "build/v1",
        "synthetic": True,
        "command": "unity build",
        "status": "success",
        "success": True,
        "errors": [],
        "cli_exit": 0,
        "marker": "Build Finished, Result: Success",
        "target": "StandaloneLinux64",
        "artifact": artifact_rel,
        "artifact_sha256": artifact_sha,
        "artifact_size": artifact_size,
        "started_at": iso(t_build_start),
        "ended_at": iso(t_build_end),
        "log": "build.log",
        "provenance": "provenance.json",
    })
    write_json(ev / "build/build-response.json", {
        "synthetic": True,
        "success": True,
        "command": "build",
        "errors": [],
        "data": {
            "target": "StandaloneLinux64",
            "outputPath": str(artifact),
            "provenance": str(build_prov),
            "logFile": str(build_log),
        },
    })
    write_json(ev / "build/artifact.json", {
        "schema": "artifact/v1",
        "synthetic": True,
        "relative_path": artifact_rel,
        "path": str(artifact),
        "artifact": artifact_rel,
        "sha256": artifact_sha,
        "bytes": artifact_size,
        "target": "StandaloneLinux64",
        "generated_at": iso(t_build_end),
    })

    captures_dir = ev / "play/captures"
    capture_entries = []
    for index, state in enumerate(CAPTURES):
        path = captures_dir / (state + ".png")
        write_png(path, 1920, 1080, *CAPTURE_COLORS[index], index)
        capture_entries.append({
            "state": state,
            "id": state,
            "file": "captures/" + state + ".png",
            "width": 1920,
            "height": 1080,
            "resolution": {"width": 1920, "height": 1080},
            "native": True,
            "editor": False,
            "upscaled": False,
            "source": "standalone-player",
            "sha256": sha256_file(path),
            "captured_at": iso(t_play_start + datetime.timedelta(seconds=10 + index * 10)),
        })
    clip = ev / "play/clip.mp4"
    ffmpeg = shutil.which("ffmpeg")
    if not ffmpeg:
        raise SystemExit("fault_fixture: ffmpeg is required to render the 20 s clip")
    subprocess.run([
        ffmpeg, "-hide_banner", "-loglevel", "error",
        "-f", "lavfi", "-i", "color=c=0x203040:s=1920x1080:r=30",
        "-t", "20", "-c:v", "libx264", "-preset", "ultrafast",
        "-pix_fmt", "yuv420p", "-movflags", "+faststart", "-y", str(clip),
    ], check=True)
    write_json(ev / "play/captures.json", {
        "schema": "captures/v1",
        "synthetic": True,
        "passed": True,
        "editor": False,
        "upscaled": False,
        "native": True,
        "required": {"width": 1920, "height": 1080, "states": CAPTURES},
        "resolution": {"width": 1920, "height": 1080},
        "native_resolution": {"width": 1920, "height": 1080},
        "width": 1920,
        "height": 1080,
        "captures": capture_entries,
        "clip": {
            "file": "clip.mp4",
            "valid": True,
            "duration_s": 20.0,
            "duration_seconds": 20.0,
            "width": 1920,
            "height": 1080,
            "sha256": sha256_file(clip),
        },
    })

    play_nonce = "fault-play-nonce-0001"
    play_run_id = "fault-play-0001"
    play_probe = probe_document(slug, play_run_id, play_nonce,
                                t_play_start + datetime.timedelta(seconds=10),
                                t_play_end, 15.2)
    play_probe["output_path"] = str(ev / "play/runprobe.json")
    write_json(ev / "play/runprobe.json", play_probe)
    write_json(ev / "play/play.json", {
        "schema": "play-verify/v1",
        "synthetic": True,
        "slug": slug,
        "passed": True,
        "failure": None,
        "exit_code": 0,
        "started_at": iso(t_play_start),
        "finished_at": iso(t_play_end),
        "run_id": play_run_id,
        "nonce": play_nonce,
        "player": {"run_id": play_run_id, "nonce": play_nonce},
        "native": {"required_width": 1920, "required_height": 1080, "fullscreen": False},
        "probe": {"editor": False, "native": True},
        "target_fps": spec["target_fps"],
        "states": CAPTURES,
        "captures": "captures.json",
        "clip": "clip.mp4",
    })
    write_json(ev / "play/live.json", {
        "schema": "play-live/v1",
        "synthetic": True,
        "editor": True,
        "passed": True,
        "failure": None,
        "run_id": play_run_id,
        "nonce": play_nonce,
        "play_entries": 1,
        "states": CAPTURES,
        "console_errors": 0,
        "generated_at": iso(t_play_end),
    })

    pointer = {"x": 3512, "y": 8}
    smoke_runs = []
    for index in range(1, 4):
        started = t_smoke_starts[index - 1]
        written = started + datetime.timedelta(seconds=60)
        run_id = "fault-smoke-run-{}".format(index)
        run_nonce = "fault-smoke-nonce-{:02d}".format(index)
        p95 = 15.0 + index / 10.0
        probe = probe_document(slug, run_id, run_nonce, started, written, p95)
        run_path = ev / ("smoke/run%d.json" % index)
        write_json(run_path, probe)
        write_json(ev / ("smoke/run%d.meta.json" % index), {
            "schema": "smoke-run-meta/v1",
            "synthetic": True,
            "run": index,
            "run_id": run_id,
            "nonce": run_nonce,
            "probe_sha256": sha256_file(run_path),
            "autostart": False,
            "input_method": "xtest-space",
            "focus_ok": True,
            "input_sent": True,
            "launch_utc": iso(started - datetime.timedelta(seconds=5)),
            "player_exit": 0,
            "wall_seconds": 64.0,
            "pointer_parked": True,
            "pointer_before": dict(pointer),
            "pointer_after": dict(pointer),
        })
        smoke_runs.append({
            "run": index,
            "run_id": run_id,
            "nonce": run_nonce,
            "frames": probe["stats"]["frames"],
            "play_frames": probe["stats"]["play_frames"],
            "play_seconds": probe["stats"]["play_seconds"],
            "p95_ms": p95,
            "fps_avg_play": probe["stats"]["fps"],
            "play_entries": 1,
            "state": "Play",
            "screen": [1920, 1080],
            "pointer_parked": True,
            "pointer_before": dict(pointer),
            "pointer_after": dict(pointer),
            "wall_seconds": 64.0,
            "player_exit": 0,
            "measurement_source": "runprobe-player",
        })
    write_json(ev / "smoke/smoke.json", {
        "schema": "smoke/v1",
        "synthetic": True,
        "status": "passed",
        "ok": True,
        "passed": True,
        "failures": [],
        "target_fps": spec["target_fps"],
        "min_frames": spec["target_fps"] * 60,
        "p95_limit_ms": 16.7 if spec["target_fps"] == 60 else 33.3,
        "threshold_ms": 16.7 if spec["target_fps"] == 60 else 33.3,
        "thresholds": {
            "runs": 3,
            "min_frames": spec["target_fps"] * 60,
            "max_p95_ms": 16.7 if spec["target_fps"] == 60 else 33.3,
        },
        "measurement_source": "runprobe-player",
        "median_p95_ms": 15.2,
        "p95_median_ms": 15.2,
        "p95_values_ms": [15.1, 15.2, 15.3],
        "p95_cv": 0.01,
        "pointer_parked": True,
        "spec_sha256": spec_sha,
        "nonce": verify_nonce,
        "runs": smoke_runs,
        "generated_at": iso(t_verify_end),
    })

    # Aggregate evidence.json is self-consistent for older consumers. D's
    # check_evidence recomputes and rewrites its own aggregate on success.
    evidence_files = {}
    for path in sorted(ev.rglob("*")):
        if path.is_file() and path.name != "evidence.json":
            evidence_files[path.relative_to(ev).as_posix()] = sha256_file(path)
    write_json(ev / "evidence.json", {
        "schema": "evidence/v1",
        "synthetic": True,
        "label": "SYNTHETIC CHECKER FIXTURE ONLY",
        "slug": slug,
        "verify_id": run_verify_id,
        "run_id": run_verify_id,
        "nonce": verify_nonce,
        "git_sha": "synthetic-fixture",
        "started_at": iso(t_verify_start),
        "finished_at": iso(t_verify_end),
        "target_fps": spec["target_fps"],
        "target_platform": spec["target_platform"],
        "artifact": artifact_rel,
        "capture_resolution": spec["capture_resolution"],
        "input_mode": spec["input_mode"],
        "acceptance_environment": spec["acceptance_environment"],
        "checks": {
            "trace": True, "toolchain": True, "spec": True,
            "quality": True, "evidence": True, "scope": True,
        },
        "files": evidence_files,
    })

    write_json(out / "FAULT_FIXTURE.json", {
        "schema": "phase2.2-fault-fixture/v1",
        "label": "SYNTHETIC CHECKER FIXTURE ONLY",
        "warning": "Not a game and not acceptance evidence. Generated for fault_accept self-tests only.",
        "slug": slug,
        "game": "games/" + slug,
        "spec": "specs/" + slug + ".json",
        "source_repo": str(repo),
        "source_commit": subprocess.run(
            ["git", "-C", str(repo), "rev-parse", "HEAD"],
            text=True, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL).stdout.strip() or "unknown",
        "generated_at": iso(utc_now()),
    })

    subprocess.run(["git", "init", "-q", str(out)], check=True)
    subprocess.run(["git", "-C", str(out), "add", "-A"], check=True)
    subprocess.run([
        "git", "-C", str(out), "-c", "user.name=fault-fixture",
        "-c", "user.email=fault-fixture@example.invalid",
        "commit", "-q", "-m", "synthetic fault fixture (checker self-test only)",
    ], check=True)

    files = sum(1 for p in out.rglob("*") if p.is_file())
    print("fault_fixture: ready {} (slug={} game={} files={})".format(
        out, slug, game, files))
    return 0


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--repo", default=str(pathlib.Path(__file__).resolve().parents[1]),
                        help="real repo to copy scaffold/scripts/schemas from")
    parser.add_argument("--out", required=True, help="disposable fixture repo to create")
    parser.add_argument("--slug", default="fixture")
    args = parser.parse_args()
    return build_fixture(args.repo, args.out, args.slug)


if __name__ == "__main__":
    sys.exit(main())
