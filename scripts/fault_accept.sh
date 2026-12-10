#!/usr/bin/env bash
# Fault acceptance: the synthetic fixture baseline must pass the checkers, each
# of the eight mandated faults must be rejected by its named checker at its
# named stall, and the whole-tree scope gate must reject an out-of-scope edit.
#
# The accepted record is hash-bound: unity/faults.accepted.json stores the
# sha256 of the faults + fixture + seed + every checker/schema/template it
# exercises. Any edit to one of those files invalidates the record, so a
# re-run (and a new commit) is required. A matching committed record is a
# no-op pass.
#
# Usage:
#   scripts/fault_accept.sh                 # verify committed acceptance, else run 8/8 and write it
#   scripts/fault_accept.sh --reaccept      # force a fresh 8/8 run and rewrite the record
#   scripts/fault_accept.sh --verify-only   # fail if the committed record is missing/stale
#   scripts/fault_accept.sh --selftest      # fixture + seed + scope unit tests; no checkers/Unity needed
#
# Full 8/8 needs the merged Phase 2.2 checkers (A's check_toolchain.sh and D's
# check_trace/check_evidence/check_spec). The first-pass --selftest is
# structure-only and never writes unity/faults.accepted.json.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE="run"
WORK="${FAULT_WORK:-/tmp/opencode/phase2.2-faults}"
ACCEPTED=""
ACCEPTED_EXPLICIT=0

while [ $# -gt 0 ]; do
  case "$1" in
    --selftest) MODE="selftest"; shift ;;
    --reaccept) MODE="reaccept"; shift ;;
    --verify-only) MODE="verify-only"; shift ;;
    --work) [ $# -ge 2 ] || { echo "fault_accept: --work needs a path" >&2; exit 2; }; WORK="$2"; shift 2 ;;
    --accepted) [ $# -ge 2 ] || { echo "fault_accept: --accepted needs a path" >&2; exit 2; }; ACCEPTED="$2"; ACCEPTED_EXPLICIT=1; shift 2 ;;
    --repo) [ $# -ge 2 ] || { echo "fault_accept: --repo needs a path" >&2; exit 2; }; REPO="$2"; shift 2 ;;
    -h|--help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "fault_accept: unknown argument: $1" >&2; exit 2 ;;
  esac
done

# The accepted record belongs to the repo being checked. --accepted overrides;
# otherwise --repo must move the default too, not just the checker source.
if [ "$ACCEPTED_EXPLICIT" -eq 0 ]; then
  ACCEPTED="$REPO/unity/faults.accepted.json"
fi

python3 - "$REPO" "$MODE" "$WORK" "$ACCEPTED" <<'PY'
import datetime
import hashlib
import json
import os
import pathlib
import re
import shutil
import struct
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

# Checkers import each other (check_evidence -> check_trace). Never let a
# checker write scripts/__pycache__: the whole-tree scope gate would correctly
# flag that as harness residue. The real verify harness must do the same.
os.environ["PYTHONDONTWRITEBYTECODE"] = "1"

REPO = pathlib.Path(sys.argv[1]).resolve()
MODE = sys.argv[2]
WORK = pathlib.Path(sys.argv[3]).resolve()
ACCEPTED = pathlib.Path(sys.argv[4]).resolve()

HASH_INPUTS = [
    "scripts/faults.json",
    "scripts/fault_fixture.py",
    "scripts/seed_fault.py",
    "scripts/fault_accept.sh",
    "scripts/check_trace.py",
    "scripts/check_evidence.py",
    "scripts/check_spec.py",
    "scripts/check_quality.py",
    "scripts/check_toolchain.sh",
    "scripts/check_scope.sh",
    "scripts/gate_lib.sh",
    "unity/schemas/spec.schema.json",
    "unity/schemas/quality.schema.json",
    "unity/schemas/evidence.schema.json",
    "unity/templates/quality.json",
    "unity/versions.env",
    "specs/fixture.json",
    "scaffold/MANIFEST.sha256",
]
REQUIRED_CHECKERS = [
    "scripts/check_trace.py",
    "scripts/check_evidence.py",
    "scripts/check_spec.py",
    "scripts/check_toolchain.sh",
    "scripts/check_scope.sh",
]
CAPTURES = ["title", "play", "win", "lose", "restart_play", "restart"]


def fail(message, code=1):
    print("fault_accept: " + message, file=sys.stderr)
    sys.exit(code)


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def compute_hash():
    digest = hashlib.sha256()
    for rel in sorted(HASH_INPUTS):
        path = REPO / rel
        if not path.is_file():
            continue
        digest.update(rel.encode())
        digest.update(b"\0")
        digest.update(path.read_bytes())
        digest.update(b"\0")
    return digest.hexdigest()


def load_json(path):
    try:
        return json.loads(path.read_text())
    except Exception:
        return None


def run(cmd, cwd, env=None):
    started = time.monotonic()
    merged = None
    if env:
        import os
        merged = os.environ.copy()
        merged.update(env)
    proc = subprocess.run(cmd, cwd=str(cwd), text=True, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, env=merged)
    return proc.returncode, proc.stdout, time.monotonic() - started


def faults_document():
    doc = load_json(REPO / "scripts/faults.json")
    if not isinstance(doc, dict) or not isinstance(doc.get("faults"), list):
        fail("scripts/faults.json is missing or malformed")
    if len(doc["faults"]) != 8:
        fail("faults.json must define exactly 8 mandated faults (got %d)" % len(doc["faults"]))
    return doc


def validate_acceptance(doc_hash):
    if not ACCEPTED.is_file():
        return False, "missing " + str(ACCEPTED)
    doc = load_json(ACCEPTED)
    if not isinstance(doc, dict):
        return False, "accepted record is not valid JSON"
    if doc.get("schema") != "phase2.2-fault-acceptance/v1":
        return False, "accepted record schema is not phase2.2-fault-acceptance/v1"
    if doc.get("faults") != 8 or doc.get("all_attributed") is not True:
        return False, "accepted record does not claim 8/8 attribution"
    if doc.get("hash") != doc_hash:
        return False, "fault/checker hash changed; acceptance invalidated (run --reaccept)"
    contract = faults_document()
    expected = [(f["id"], f["stall"], f["checker"]) for f in contract["faults"]]
    results = doc.get("results") or []
    got = [(r.get("id"), r.get("stall"), r.get("checker")) for r in results]
    if got != expected:
        return False, "accepted results do not match faults.json ids/stalls/checkers"
    if not all(r.get("attributed") is True for r in results):
        return False, "accepted results include an unattributed fault"
    # "Committed accepted hash" means the record must itself be committed and
    # clean: an uncommitted rewrite cannot silently re-bless a changed checker.
    if (REPO / ".git").exists():
        tracked = subprocess.run(
            ["git", "-C", str(REPO), "ls-files", "--error-unmatch",
             "unity/faults.accepted.json"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if tracked.returncode != 0:
            return False, "unity/faults.accepted.json is not tracked; commit it"
        dirty = subprocess.run(
            ["git", "-C", str(REPO), "diff", "--quiet", "--",
             "unity/faults.accepted.json"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        staged = subprocess.run(
            ["git", "-C", str(REPO), "diff", "--cached", "--quiet", "--",
             "unity/faults.accepted.json"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if dirty.returncode != 0 or staged.returncode != 0:
            return False, "unity/faults.accepted.json has uncommitted changes; commit it"
    return True, "8/8 hash matches"


def checker_command(fixture, checker):
    game = fixture / "games/fixture"
    spec = fixture / "specs/fixture.json"
    if checker == "check_trace":
        return ([sys.executable, str(fixture / "scripts/check_trace.py"),
                "--game", str(game), "--spec", str(spec),
                "--xml", str(game / "evidence/tests/playmode.xml"),
                "--scaffold", str(fixture / "scaffold")], None)
    if checker == "check_evidence":
        cmd = [sys.executable, str(fixture / "scripts/check_evidence.py"),
               "--game", str(game), "--spec", str(spec),
               "--evidence", str(game / "evidence")]
        # D's F8 adds --allow-synthetic (default off) so a real run still
        # rejects synthetic evidence while fault acceptance can exercise the
        # same checker on the clearly-labelled fixture.
        try:
            script_text = (fixture / "scripts/check_evidence.py").read_text(errors="replace")
        except OSError:
            script_text = ""
        if "--allow-synthetic" in script_text:
            cmd.append("--allow-synthetic")
        return (cmd, None)
    if checker == "check_spec":
        return ([sys.executable, str(fixture / "scripts/check_spec.py"),
                "--spec", str(spec), "--game", str(game)], None)
    if checker == "check_toolchain":
        return (["bash", str(fixture / "scripts/check_toolchain.sh"), str(game)],
                {"SPEC": str(spec)})
    if checker == "check_quality":
        return ([sys.executable, str(fixture / "scripts/check_quality.py"),
                "--quality", str(fixture / "unity/templates/quality.json"),
                "--spec", str(spec)], None)
    if checker == "check_scope":
        return (["bash", str(fixture / "scripts/check_scope.sh"),
                "--game", str(game), "--repo", str(fixture)], None)
    raise SystemExit("unknown checker: " + checker)


def missing_checkers():
    return [rel for rel in REQUIRED_CHECKERS if not (REPO / rel).is_file()]


def make_fixture(destination):
    destination.parent.mkdir(parents=True, exist_ok=True)
    rc, out, _ = run([sys.executable, str(REPO / "scripts/fault_fixture.py"),
                      "--repo", str(REPO), "--out", str(destination)], cwd=REPO)
    if rc != 0:
        fail("fixture generation failed:\n" + out)
    return destination


def relocate(fixture, run_dir):
    """Point absolute fixture paths inside copied evidence at the run copy."""
    old = str(fixture)
    new = str(run_dir)
    for path in (run_dir / "games/fixture/evidence").rglob("*.json"):
        text = path.read_text()
        if old in text:
            path.write_text(text.replace(old, new))


def copy_fixture(source, destination):
    if destination.exists():
        shutil.rmtree(destination)
    shutil.copytree(source, destination)
    return destination


def gate_named(output, stall):
    return re.search(r"(?<![A-Za-z0-9])" + re.escape(stall) + r"(?![0-9])", output) is not None


def write_json(path, doc):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(doc, indent=2) + "\n")


def test_cases(path):
    try:
        root = ET.parse(path).getroot()
    except Exception:
        return None
    return root.findall(".//test-case")


def png_size(path):
    data = path.read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n" or len(data) < 24:
        return None
    return struct.unpack(">II", data[16:24])


def assert_ok(name, condition, detail, results):
    results.append({"check": name, "ok": bool(condition), "detail": detail})
    print(("PASS " if condition else "FAIL ") + name + (": " + detail if detail else ""))
    return bool(condition)


def selftest():
    root = WORK / "selftest"
    if root.exists():
        shutil.rmtree(root)
    root.mkdir(parents=True)
    fixture = make_fixture(root / "fixture-base")
    game = fixture / "games/fixture"
    spec = load_json(fixture / "specs/fixture.json")
    results = []
    all_ok = True

    def check(name, condition, detail=""):
        nonlocal all_ok
        all_ok = assert_ok(name, condition, detail, results) and all_ok

    check("fixture labelled synthetic",
          (load_json(fixture / "FAULT_FIXTURE.json") or {}).get("label") ==
          "SYNTHETIC CHECKER FIXTURE ONLY")
    required_fields = ["slug", "target_platform", "artifact", "capture_resolution",
                       "target_fps", "input_mode", "acceptance_environment"]
    check("spec carries 2.2 fields",
          all(key in (spec or {}) for key in required_fields),
          str(sorted((spec or {}).keys())[:8]) + "...")
    check("spec pins acceptance_environment", (spec or {}).get("acceptance_environment") ==
          "StandaloneLinux64")
    check("spec artifact fallback",
          (spec or {}).get("artifact") == "Builds/fixture.x86_64")
    check("root/game spec agree",
          load_json(game / "spec.json") == spec and
          load_json(game / "specs/fixture.json") == spec)

    edit = test_cases(game / "evidence/tests/editmode.xml")
    play = test_cases(game / "evidence/tests/playmode.xml")
    check("EditMode XML has 5 passing cases",
          edit is not None and len(edit) == 5 and
          all(c.get("result") == "Passed" for c in edit))
    check("PlayMode XML has 7 passing AC cases",
          play is not None and len(play) == 7 and
          all(c.get("result") == "Passed" for c in play) and
          all(any(("AC%d_" % i) in (c.get("name") or "") for c in play) for i in range(1, 8)))
    for xml_name in ("editmode.xml", "playmode.xml"):
        xml_root = ET.parse(game / "evidence/tests" / xml_name).getroot()
        check("%s has start/end times" % xml_name,
              xml_root.get("start-time") is not None and xml_root.get("end-time") is not None)
    check("tests.json reports passed",
          (load_json(game / "evidence/tests/tests.json") or {}).get("status") == "passed")

    captures = load_json(game / "evidence/play/captures.json") or {}
    entries = captures.get("captures") or []
    check("six captures in required state order", [e.get("state") for e in entries] == CAPTURES)
    check("captures are native 1920x1080",
          all(e.get("native") is True and e.get("editor") is False and
              png_size(game / "evidence/play" / e.get("file", "")) == (1920, 1080)
              for e in entries))
    check("clip is 20 s", float((captures.get("clip") or {}).get("duration_seconds", 0)) >= 19.5)

    smoke = load_json(game / "evidence/smoke/smoke.json") or {}
    runs = smoke.get("runs") or []
    check("smoke has three runs", len(runs) == 3)
    check("smoke is externally measured",
          smoke.get("measurement_source") == "runprobe-player")
    for index in (1, 2, 3):
        probe = load_json(game / ("evidence/smoke/run%d.json" % index)) or {}
        meta = load_json(game / ("evidence/smoke/run%d.meta.json" % index)) or {}
        stats = probe.get("stats") or {}
        check("smoke run%d is a player probe with 60 s stats" % index,
              probe.get("editor") is False and probe.get("final") is True and
              probe.get("play_entries") == 1 and
              (probe.get("resolution") or {}).get("width") == 1920 and
              int(stats.get("samples", 0)) > 0 and int(stats.get("play_frames", 0)) >= 3600 and
              float(stats.get("play_seconds", 0)) >= 59.0 and
              float(stats.get("p95_ms", 999)) <= 16.7)
        check("smoke run%d meta hash-binds the probe" % index,
              meta.get("run_id") == probe.get("run_id") and
              meta.get("nonce") == probe.get("nonce") and
              meta.get("probe_sha256") ==
              sha(game / ("evidence/smoke/run%d.json" % index)))

    build = load_json(game / "evidence/build/artifact.json") or {}
    artifact = game / (spec or {}).get("artifact", "")
    check("artifact is a real ELF stub", artifact.is_file() and
          artifact.read_bytes()[:4] == b"\x7fELF")
    check("artifact hash matches", artifact.is_file() and sha(artifact) == build.get("sha256"))
    check("build log names success",
          "Build Finished, Result: Success" in
          (game / "evidence/build/build.log").read_text())
    meta = load_json(game / "evidence/verify-meta.json") or {}
    probe = load_json(game / "evidence/play/runprobe.json") or {}
    check("verify-meta records passed stages",
          meta.get("status") == "passed" and
          (meta.get("exit_codes") or {}) == {"test": 0, "build": 0, "play": 0, "smoke": 0})
    check("play probe nonce matches play.json",
          probe.get("nonce") == (load_json(game / "evidence/play/play.json") or {}).get("nonce") and
          bool(probe.get("nonce")))
    check("live.json records passed live Editor",
          (load_json(game / "evidence/play/live.json") or {}).get("editor") is True and
          (load_json(game / "evidence/play/live.json") or {}).get("passed") is True)
    status = subprocess.run(["git", "-C", str(fixture), "status", "--porcelain"],
                            text=True, stdout=subprocess.PIPE).stdout.strip()
    check("fixture git tree clean", status == "")


    expected_paths = {
        "zero_tests": "games/fixture/evidence/tests/playmode.xml",
        "missing_ac_scenario": "games/fixture/evidence/tests/playmode.xml",
        "legacy_input_mode": "games/fixture/ProjectSettings/ProjectSettings.asset",
        "no_input_fixture": "games/fixture/Assets/Tests/PlayMode/AcceptanceTests.cs",
        "upscaled_capture": "games/fixture/evidence/play/captures.json",
        "self_reported_fps": "games/fixture/evidence/smoke/run1.json",
        "stray_restart": "games/fixture/evidence/smoke/run1.json",
        "missing_target_platform": "specs/fixture.json",
    }
    contract = faults_document()
    seeded = {}
    for fault in contract["faults"]:
        run_dir = root / ("seed-" + fault["id"])
        copy_fixture(fixture, run_dir)
        rc, out, _ = run([sys.executable, str(REPO / "scripts/seed_fault.py"),
                          "--fault", fault["mutation"], "--repo", str(run_dir)], cwd=REPO)
        check("seed %s applies" % fault["id"], rc == 0, out.strip())
        changed = subprocess.run(
            ["git", "-C", str(run_dir), "diff", "--name-only"],
            text=True, stdout=subprocess.PIPE).stdout.splitlines()
        check("seed %s stays narrow" % fault["id"],
              expected_paths[fault["id"]] in changed,
              "changed=" + ",".join(changed[:4]))
        seeded[fault["id"]] = {"rc": rc, "changed": changed}

    run_zero = root / "seed-zero_tests"
    check("zero_tests XML has zero cases",
          len(test_cases(run_zero / "games/fixture/evidence/tests/playmode.xml") or []) == 0)
    run_missing = root / "seed-missing_ac_scenario"
    cases = test_cases(run_missing / "games/fixture/evidence/tests/playmode.xml") or []
    check("missing_ac_scenario drops AC5",
          len(cases) == 6 and all("AC5_" not in (c.get("name") or "") for c in cases))
    run_legacy = root / "seed-legacy_input_mode"
    check("legacy_input_mode sets activeInputHandler 0",
          "activeInputHandler: 0" in
          (run_legacy / "games/fixture/ProjectSettings/ProjectSettings.asset").read_text())
    run_noinput = root / "seed-no_input_fixture"
    test_path = run_noinput / "games/fixture/Assets/Tests/PlayMode/AcceptanceTests.cs"
    test_text = test_path.read_text()
    manifest_entry = None
    for line in (run_noinput / "scaffold/MANIFEST.sha256").read_text().splitlines():
        parts = line.split(None, 1)
        if len(parts) == 2 and parts[1].strip() == "Assets/Tests/PlayMode/AcceptanceTests.cs":
            manifest_entry = parts[0]
    check("no_input_fixture removes every input marker",
          "InputTestFixture" not in test_text and "keyboard." not in test_text and
          "unboundInput." in test_text)
    check("no_input_fixture no longer hash-matches the scaffold template",
          manifest_entry is not None and manifest_entry != sha(test_path))
    run_upscale = root / "seed-upscaled_capture"
    up_entry = (load_json(run_upscale / "games/fixture/evidence/play/captures.json") or {}).get("captures", [{}])[0]
    check("upscaled_capture flags an Editor upscale",
          up_entry.get("native") is False and up_entry.get("upscaled") is True and
          up_entry.get("source_width") == 918 and up_entry.get("source_height") == 416)
    run_fps = root / "seed-self_reported_fps"
    fps_probe = load_json(run_fps / "games/fixture/evidence/smoke/run1.json") or {}
    check("self_reported_fps removes external samples",
          "samples" not in (fps_probe.get("stats") or {}) and
          fps_probe.get("fps_self_reported") == 60.0 and
          (load_json(run_fps / "games/fixture/evidence/smoke/smoke.json") or {}).get("measurement_source") ==
          "game-self-report")
    run_restart = root / "seed-stray_restart"
    restart_probe = load_json(run_restart / "games/fixture/evidence/smoke/run1.json") or {}
    check("stray_restart records two Play entries",
          restart_probe.get("play_entries") == 2 and
          (load_json(run_restart / "games/fixture/evidence/smoke/smoke.json") or {})["runs"][0]["play_entries"] == 2)
    run_platform = root / "seed-missing_target_platform"
    check("missing_target_platform removes the field everywhere",
          all("target_platform" not in (load_json(path) or {}) for path in (
              run_platform / "specs/fixture.json",
              run_platform / "games/fixture/spec.json",
              run_platform / "games/fixture/specs/fixture.json")))


    # Ninth control: the scope gate itself. Baseline passes; tracked, staged,
    # untracked, ignored, and index-flag harness cases must fail; in-scope edits
    # and an in-scope game-root symlink must pass.
    scope_results = {}
    base_scope = copy_fixture(fixture, root / "scope-baseline")
    rc, out, _ = run(checker_command(base_scope, "check_scope")[0], cwd=base_scope)
    scope_results["baseline"] = {"exit": rc, "output": out.strip().splitlines()[-1:]}
    check("check_scope passes the frozen fixture tree", rc == 0)

    def scope_case(name, mutate, expect_pass=False, expect_text=""):
        copy = copy_fixture(fixture, root / ("scope-" + name))
        mutate(copy)
        rc, out, _ = run(checker_command(copy, "check_scope")[0], cwd=copy)
        scope_results[name] = {"exit": rc, "output": out.strip().splitlines()[-1:]}
        ok = (rc == 0) if expect_pass else (rc != 0 and expect_text in out)
        check("check_scope " + ("allows " if expect_pass else "rejects ") + name,
              ok, out.strip().splitlines()[-1] if out else "")

    def tracked_edit(copy):
        path = copy / "scripts/check_manifests.sh"
        path.write_text(path.read_text() + "\n# synthetic out-of-scope edit\n")

    scope_case("out_of_scope_edit", tracked_edit, expect_text="out-of-scope")
    scope_case("untracked_out_of_scope",
              lambda copy: (copy / "notes-out-of-scope.txt").write_text("synthetic\n"),
              expect_text="out-of-scope")
    def ignored_edit(copy):
        path = copy / "artifacts/evil.txt"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("synthetic\n")
    scope_case("ignored_out_of_scope", ignored_edit, expect_text="out-of-scope")

    def staged_edit_then_restore(copy):
        path = "scripts/check_manifests.sh"
        target = copy / path
        target.write_text(target.read_text() + "\n# synthetic staged edit\n")
        run(["git", "-C", str(copy), "add", "--", path], cwd=copy)
        run(["git", "-C", str(copy), "restore", "--worktree", "--source=HEAD", "--", path],
            cwd=copy)
    scope_case("staged_out_of_scope_edit", staged_edit_then_restore,
              expect_text="staged change")

    def staged_new_then_delete(copy):
        path = "staged-new-harness.txt"
        target = copy / path
        target.write_text("synthetic staged new harness file\n")
        run(["git", "-C", str(copy), "add", "--", path], cwd=copy)
        target.unlink()
    scope_case("staged_new_out_of_scope", staged_new_then_delete,
              expect_text="staged change")

    def assume_unchanged_edit(copy):
        path = "scripts/check_manifests.sh"
        run(["git", "-C", str(copy), "update-index", "--assume-unchanged", "--", path],
            cwd=copy)
        target = copy / path
        target.write_text(target.read_text() + "\n# hidden by assume-unchanged\n")
    scope_case("assume_unchanged_out_of_scope", assume_unchanged_edit,
              expect_text="non-H index flag")

    def game_root_link(copy):
        os.symlink(".", copy / "games/fixture/self")
    scope_case("game_root_symlink", game_root_link, expect_pass=True)

    def in_game_edit(copy):
        path = copy / "games/fixture/Assets/Scripts/GameRoot.cs"
        path.write_text(path.read_text() + "\n// synthetic in-scope edit\n")
    scope_case("in_scope_edit", in_game_edit, expect_pass=True)

    head = subprocess.run(
        ["git", "-C", str(REPO), "rev-parse", "HEAD"], text=True,
        stdout=subprocess.PIPE).stdout.strip()
    dirty = subprocess.run(
        ["git", "-C", str(REPO), "status", "--porcelain"], text=True,
        stdout=subprocess.PIPE).stdout.strip()
    summary = {
        "schema": "phase2.2-fault-selftest/v1",
        "label": "SYNTHETIC CHECKER FIXTURE SELF-TEST ONLY",
        "synthetic_only": True,
        "generated_at": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "source_commit": ("working-tree (uncommitted)" if dirty else head),
        "hash": compute_hash(),
        "all_ok": all_ok,
        "checks": results,
        "seeded": seeded,
        "scope": scope_results,
        "note": "Structure-only. The real 8/8 checker attribution runs after the A/D merge.",
    }
    write_json(root / "selftest.json", summary)
    print("fault_accept selftest: {} checks, all_ok={} -> {}".format(
        len(results), all_ok, root / "selftest.json"))
    return 0 if all_ok else 1


def real_run():
    missing = missing_checkers()
    if missing:
        fail("not ready: full 8/8 needs merged checkers; missing: " + ", ".join(missing) +
             ". Run --selftest now; the orchestrator resumes fault acceptance after merge.")
    contract = faults_document()
    root = WORK / "accept"
    if root.exists():
        shutil.rmtree(root)
    root.mkdir(parents=True)
    fixture = make_fixture(root / "fixture-base")

    baseline = {}
    for checker in contract.get("baseline_checkers", []):
        cmd, env = checker_command(fixture, checker)
        rc, out, elapsed = run(cmd, cwd=fixture, env=env)
        baseline[checker] = {"exit": rc, "seconds": round(elapsed, 2),
                             "output": out.strip().splitlines()[-3:]}
        print(("GATE PASS: baseline accepts fixture via {}" if rc == 0
               else "GATE FAIL: baseline rejected by {}").format(checker))
        if rc != 0:
            fail("baseline {} failed on the valid fixture:\n{}".format(checker, out))
    for checker in contract.get("baseline_optional", []):
        script = fixture / "scripts" / (checker + ".py")
        quality = fixture / "unity/templates/quality.json"
        if not script.is_file() or not quality.is_file():
            print("baseline: {} skipped (not present in this merge)".format(checker))
            baseline[checker] = {"exit": None, "skipped": True}
            continue
        cmd, env = checker_command(fixture, checker)
        rc, out, elapsed = run(cmd, cwd=fixture, env=env)
        baseline[checker] = {"exit": rc, "seconds": round(elapsed, 2),
                             "output": out.strip().splitlines()[-3:]}
        if rc != 0:
            fail("baseline {} failed on the valid fixture:\n{}".format(checker, out))
        print("GATE PASS: baseline accepts fixture via {}".format(checker))

    results = []
    for fault in contract["faults"]:
        run_dir = copy_fixture(fixture, root / ("run-" + fault["id"]))
        relocate(fixture, run_dir)
        rc, out, _ = run([sys.executable, str(REPO / "scripts/seed_fault.py"),
                          "--fault", fault["mutation"], "--repo", str(run_dir)], cwd=REPO)
        if rc != 0:
            fail("could not seed {}:\n{}".format(fault["id"], out))
        cmd, env = checker_command(run_dir, fault["checker"])
        rc, out, elapsed = run(cmd, cwd=run_dir, env=env)
        # The named checker must reject the mutant. S-codes are recorded when
        # the checker prints them, but the contract mapping is the table; some
        # checkers use invariant labels ([upscaled], [short-play], ...) instead.
        attributed = rc != 0
        stall_named = gate_named(out, fault["stall"])
        record = {
            "id": fault["id"],
            "stall": fault["stall"],
            "checker": fault["checker"],
            "mutation": fault["mutation"],
            "exit": rc,
            "attributed": attributed,
            "stall_named_in_output": stall_named,
            "seconds": round(elapsed, 2),
            "output": [line for line in out.splitlines() if "FAIL" in line or fault["stall"] in line][:4],
        }
        results.append(record)
        if not attributed:
            fail("{} was accepted by {} (exit {}):\n{}".format(
                fault["id"], fault["checker"], rc, out))
        print("GATE {} PASS: {} rejects {} (exit {})".format(
            fault["stall"], fault["checker"], fault["id"], rc))

    # Ninth negative control: scope gate on a clean fixture and three seeded
    # out-of-scope files. The mandated 8/8 table stays exactly eight entries.
    scope = copy_fixture(fixture, root / "scope-control")
    rc, out, _ = run(checker_command(scope, "check_scope")[0], cwd=scope)
    if rc != 0:
        fail("check_scope rejected the clean fixture:\n" + out)
    controls = []
    for name, rel, text in (
        ("out_of_scope_edit", "scripts/check_manifests.sh", "\n# synthetic out-of-scope edit\n"),
        ("untracked_out_of_scope", "notes-out-of-scope.txt", "synthetic\n"),
        ("ignored_out_of_scope", "artifacts/evil.txt", "synthetic\n"),
    ):
        copy = copy_fixture(fixture, root / ("scope-" + name))
        target = copy / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text((target.read_text() if target.is_file() else "") + text)
        rc, out, _ = run(checker_command(copy, "check_scope")[0], cwd=copy)
        ok = rc != 0 and "out-of-scope" in out
        controls.append({"id": name, "exit": rc, "rejected": ok,
                         "output": out.strip().splitlines()[-2:]})
        if not ok:
            fail("check_scope did not reject {}:\n{}".format(name, out))
        print("GATE S1 PASS: check_scope rejects {}".format(name))

    doc = {
        "schema": "phase2.2-fault-acceptance/v1",
        "label": "SYNTHETIC CHECKER FIXTURE ONLY — fault attribution, not acceptance evidence",
        "synthetic_only": True,
        "faults": len(results),
        "all_attributed": all(r["attributed"] for r in results),
        "hash": compute_hash(),
        "hash_inputs": [rel for rel in HASH_INPUTS if (REPO / rel).is_file()],
        "accepted_at": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "baseline": baseline,
        "results": results,
        "negative_control": {"checker": "check_scope", "clean_fixture": "pass",
                             "controls": controls},
    }
    write_json(ACCEPTED, doc)
    print("fault_accept: {}/8 -> {}".format(len(results), ACCEPTED))
    print("fault_accept: commit unity/faults.accepted.json before running make verify")
    return 0 if len(results) == 8 and doc["all_attributed"] else 1


def main():
    if MODE == "selftest":
        return selftest()
    doc_hash = compute_hash()
    valid, why = validate_acceptance(doc_hash)
    if MODE == "verify-only":
        if not valid:
            fail("committed fault acceptance is not valid: " + why)
        print("GATE S1 PASS: fault acceptance committed 8/8 (hash {}…)".format(doc_hash[:12]))
        return 0
    if MODE != "reaccept" and valid:
        print("GATE S1 PASS: fault acceptance committed 8/8 (hash {}…); no re-run".format(doc_hash[:12]))
        return 0
    if MODE == "run" and not valid:
        print("fault_accept: {}; running 8/8".format(why))
    return real_run()


if __name__ == "__main__":
    sys.exit(main())
PY
