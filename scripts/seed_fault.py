#!/usr/bin/env python3
"""Seed exactly one named fault into a fresh synthetic fixture copy.

Every mutation is seed-only: it touches the fixture mini-repo, never the real
repo, scaffold, spec or checker. `fault_accept.sh` copies the valid baseline
fixture, applies one mutation, then requires the named checker to reject it.
"""
import argparse
import hashlib
import json
import pathlib
import re
import sys
import xml.etree.ElementTree as ET

FAULTS = (
    "zero_tests", "missing_ac_scenario", "legacy_input_mode", "no_input_fixture",
    "upscaled_capture", "self_reported_fps", "stray_restart", "missing_target_platform",
)


def load(path):
    return json.loads(path.read_text())


def save(path, doc):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(doc, indent=2) + "\n")


def sha256_file(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def refresh_evidence_aggregate(game):
    """Keep evidence.json hashes consistent after a semantic mutation.

    The aggregate is redundant provenance; the fault must be caught by the
    named semantic check, not by a stale self-hash. A dishonest real run could
    rewrite this too, so no gate trusts the aggregate over the raw files.
    """
    ev = game / "evidence"
    aggregate = ev / "evidence.json"
    if not aggregate.is_file():
        return
    doc = load(aggregate)
    files = {}
    for path in sorted(ev.rglob("*")):
        if path.is_file() and path.name != "evidence.json":
            files[path.relative_to(ev).as_posix()] = sha256_file(path)
    doc["files"] = files
    save(aggregate, doc)


def refresh_smoke_meta(evidence, index):
    """Keep the run meta hash bound to the mutated probe so the named fault,
    not a stale digest, is the reason the checker rejects the run."""
    run_path = evidence / ("smoke/run%d.json" % index)
    meta_path = evidence / ("smoke/run%d.meta.json" % index)
    if meta_path.is_file():
        meta = load(meta_path)
        meta["probe_sha256"] = sha256_file(run_path)
        save(meta_path, meta)


def zero_tests(xml):
    xml.write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<test-run id="1" testcasecount="0" result="Passed" total="0" passed="0" '
        'failed="0" inconclusive="0" skipped="0">\n'
        '  <test-suite type="TestSuite" name="Empty" testcasecount="0" result="Passed" '
        'total="0" passed="0" failed="0" />\n'
        '</test-run>\n')


def missing_ac_scenario(xml, ac="AC5"):
    tree = ET.parse(xml)
    root = tree.getroot()
    removed = 0
    for parent in root.iter():
        for child in list(parent):
            if child.tag == "test-case" and ac + "_" in (child.get("name") or ""):
                parent.remove(child)
                removed += 1
    if removed == 0:
        raise SystemExit("seed_fault: {} case not found in {}".format(ac, xml))
    cases = len(root.findall(".//test-case"))
    for element in root.iter():
        if "testcasecount" in element.attrib:
            element.set("testcasecount", str(cases))
        for attr in ("total", "passed"):
            if attr in element.attrib:
                element.set(attr, str(cases))
        if "failed" in element.attrib:
            element.set("failed", "0")
    if hasattr(ET, "indent"):
        ET.indent(tree, space="  ")
    tree.write(xml, encoding="utf-8", xml_declaration=True)


def legacy_input_mode(settings):
    text = settings.read_text()
    new, count = re.subn(r"^  activeInputHandler: 1$", "  activeInputHandler: 0",
                         text, flags=re.M)
    if count != 1:
        raise SystemExit("seed_fault: activeInputHandler: 1 not found in {}".format(settings))
    settings.write_text(new)


def no_input_fixture(game):
    """Replace the game's acceptance tests with a state-only fake.

    The scaffold template is hash-bound and stays untouched, so check_trace
    rejects the game copy: a no-input test suite cannot fake the acceptance
    contract. This is the S6 surface.
    """
    game_test = game / "Assets/Tests/PlayMode/AcceptanceTests.cs"
    text = game_test.read_text()
    if "InputTestFixture" not in text:
        raise SystemExit("seed_fault: InputTestFixture marker missing in {}".format(game_test))
    text = text.replace("InputTestFixture", "StateOnlyFixture")
    text = text.replace("keyboard.", "unboundInput.")
    game_test.write_text(text)
    game_test.chmod(0o644)


def upscaled_capture(captures):
    doc = load(captures)
    entries = doc.get("captures") or []
    if not entries:
        raise SystemExit("seed_fault: captures.json has no captures")
    entries[0]["native"] = False
    entries[0]["upscaled"] = True
    entries[0]["source"] = "editor-game-view-upscale"
    entries[0]["source_width"] = 918
    entries[0]["source_height"] = 416
    entries[0]["note"] = "Editor Game-view upscale, not native 1920x1080"
    save(captures, doc)


def self_reported_fps(evidence, smoke):
    """Remove the external RunProbe stats and leave a game-authored FPS claim."""
    run1 = evidence / "smoke/run1.json"
    doc = load(run1)
    doc["stats"] = {"fps": 60.0, "source": "game-self-report"}
    doc["fps_self_reported"] = 60.0
    doc["measurement_source"] = "game-self-report"
    save(run1, doc)
    refresh_smoke_meta(evidence, 1)
    smoke_doc = load(smoke)
    smoke_doc["measurement_source"] = "game-self-report"
    smoke_doc["fps_source"] = "game-self-report"
    save(smoke, smoke_doc)


def stray_restart(evidence, smoke):
    run1 = evidence / "smoke/run1.json"
    doc = load(run1)
    doc["play_entries"] = 2
    doc["note"] = "second Play entry from an unexplained external input"
    save(run1, doc)
    refresh_smoke_meta(evidence, 1)
    smoke_doc = load(smoke)
    runs = smoke_doc.get("runs") or []
    if runs:
        runs[0]["play_entries"] = 2
    save(smoke, smoke_doc)


def missing_target_platform(paths):
    for path in paths:
        if not path.is_file():
            raise SystemExit("seed_fault: missing spec copy {}".format(path))
        doc = load(path)
        doc.pop("target_platform", None)
        save(path, doc)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--fault", required=False)
    parser.add_argument("--repo", required=False)
    parser.add_argument("--slug", default="fixture")
    args, extra = parser.parse_known_args()
    if args.fault is None and extra:
        args.fault = extra.pop(0)
    if args.repo is None and extra:
        args.repo = extra.pop(0)
    if extra:
        parser.error("unexpected arguments: {}".format(extra))
    if not args.fault or not args.repo:
        parser.error("usage: seed_fault.py --fault <id> --repo <fixture-repo>")
    if args.fault not in FAULTS:
        print("seed_fault: unknown fault: {}".format(args.fault), file=sys.stderr)
        return 2

    repo = pathlib.Path(args.repo).resolve()
    slug = args.slug
    meta_path = repo / "FAULT_FIXTURE.json"
    if meta_path.is_file():
        slug = load(meta_path).get("slug", slug)
    game = repo / "games" / slug
    if not game.is_dir():
        raise SystemExit("seed_fault: no fixture game at {}".format(game))
    spec_root = repo / "specs" / (slug + ".json")
    spec_copies = [spec_root, game / "spec.json", game / "specs" / (slug + ".json")]
    evidence = game / "evidence"

    if args.fault == "zero_tests":
        zero_tests(evidence / "tests/playmode.xml")
    elif args.fault == "missing_ac_scenario":
        missing_ac_scenario(evidence / "tests/playmode.xml")
    elif args.fault == "legacy_input_mode":
        legacy_input_mode(game / "ProjectSettings/ProjectSettings.asset")
    elif args.fault == "no_input_fixture":
        no_input_fixture(game)
    elif args.fault == "upscaled_capture":
        upscaled_capture(evidence / "play/captures.json")
    elif args.fault == "self_reported_fps":
        self_reported_fps(evidence, evidence / "smoke/smoke.json")
    elif args.fault == "stray_restart":
        stray_restart(evidence, evidence / "smoke/smoke.json")
    elif args.fault == "missing_target_platform":
        missing_target_platform(spec_copies)

    refresh_evidence_aggregate(game)
    print("seed_fault: seeded {} at {}".format(args.fault, repo))
    return 0


if __name__ == "__main__":
    sys.exit(main())
