#!/usr/bin/env python3
"""check_trace.py - hash-bound AC traceability for a candidate game.

The game copy of the acceptance template is never trusted:

1. `Assets/Tests/PlayMode/AcceptanceTests.cs` and `AC-MANIFEST.json` are hashed
   against `scaffold/MANIFEST.sha256` (the repository copy, not the game's
   manifest or the copy-time sidecar).
2. The AC-MANIFEST mapping is read from the hashed scaffold copy, and each
   method name must resolve to a `[UnityTest]` method in the hashed source.
3. Every spec acceptance entry must carry the same meaning as AC-MANIFEST.
4. Every named method must appear exactly once in the PlayMode XML and pass.
   A zero-test run fails, and any non-passing PlayMode case fails.

Usage:
  scripts/check_trace.py --game GAMES/<slug> --spec specs/<slug>.json \
    --xml GAMES/<slug>/evidence/tests/playmode.xml --scaffold scaffold

Exit codes: 0 pass, 1 named gate failure, 2 usage/IO error.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
sys.dont_write_bytecode = True
import xml.etree.ElementTree as ET
from pathlib import Path

TEST_REL = "Assets/Tests/PlayMode/AcceptanceTests.cs"
MANIFEST_REL = "Assets/Tests/PlayMode/AC-MANIFEST.json"
FIXTURE_CLASS = "Scaffold.Tests.PlayMode.AcceptanceTests"


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def load_scaffold_manifest(scaffold: Path) -> dict[str, str]:
    manifest = scaffold / "MANIFEST.sha256"
    if not manifest.is_file():
        raise FileNotFoundError(f"missing scaffold manifest {manifest}")
    entries: dict[str, str] = {}
    for line in manifest.read_text(encoding="utf-8").splitlines():
        parts = line.split()
        if len(parts) >= 2:
            entries[parts[1]] = parts[0]
    return entries


def load_json(path: Path) -> dict:
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
        raise ValueError(f"cannot read JSON {path}: {exc}") from exc
    if not isinstance(document, dict):
        raise ValueError(f"{path} is not a JSON object")
    return document


def loaded_manifest_entries(document: dict, source: str) -> tuple[list[dict], list[str]]:
    errors: list[str] = []
    entries = document.get("acceptance")
    if not isinstance(entries, list) or not entries:
        return [], [f"[manifest] {source}: acceptance must be a non-empty array"]
    seen: set[str] = set()
    for index, entry in enumerate(entries):
        if not isinstance(entry, dict):
            errors.append(f"[manifest] {source}: acceptance[{index}] must be an object")
            continue
        ac_id = entry.get("id")
        method = entry.get("test")
        means = entry.get("means")
        if not isinstance(ac_id, str) or not ac_id:
            errors.append(f"[manifest] {source}: acceptance[{index}].id must be a string")
            continue
        if ac_id in seen:
            errors.append(f"[manifest] {source}: duplicate id {ac_id}")
        seen.add(ac_id)
        if not isinstance(method, str) or not method:
            errors.append(f"[manifest] {ac_id}: test must be a non-empty string")
        if not isinstance(means, str) or not means:
            errors.append(f"[manifest] {ac_id}: means must be a non-empty string")
    return entries, errors


def method_declarations(source_text: str, method: str) -> int:
    pattern = re.compile(r"public\s+IEnumerator\s+" + re.escape(method) + r"\s*\(")
    return len(pattern.findall(source_text))


def test_case_cases(root: ET.Element) -> list[dict]:
    cases: list[dict] = []
    for case in root.iter("test-case"):
        fullname = case.get("fullname") or ""
        methodname = case.get("methodname") or fullname.rsplit(".", 1)[-1]
        cases.append(
            {
                "name": case.get("name") or "",
                "fullname": fullname,
                "methodname": methodname,
                "classname": case.get("classname") or "",
                "result": case.get("result") or "",
            }
        )
    return cases


def case_is_fixture(case: dict, method: str) -> bool:
    if case["methodname"] != method:
        return False
    classname = case["classname"]
    fullname = case["fullname"]
    return (
        classname == FIXTURE_CLASS
        or fullname == f"{FIXTURE_CLASS}.{method}"
        or fullname.endswith(f".{FIXTURE_CLASS}.{method}")
    )


def evaluate(game: Path, spec_path: Path, xml_path: Path, scaffold: Path) -> dict:
    """Return a structured result instead of exiting, so check_evidence can reuse it."""
    errors: list[str] = []
    warnings: list[str] = []
    result: dict = {
        "ok": False,
        "errors": errors,
        "warnings": warnings,
        "scaffold_manifest": str(scaffold / "MANIFEST.sha256"),
        "hashes": {},
        "ids": [],
        "methods": {},
        "test_count": 0,
        "passed_count": 0,
    }

    for label, path in (("game", game), ("spec", spec_path), ("xml", xml_path), ("scaffold", scaffold)):
        if not path.exists():
            errors.append(f"[io] {label} path does not exist: {path}")
    if errors:
        return result

    try:
        manifest = load_scaffold_manifest(scaffold)
    except (OSError, UnicodeDecodeError) as exc:
        errors.append(f"[manifest] {exc}")
        return result

    for relative in (TEST_REL, MANIFEST_REL):
        if relative not in manifest:
            errors.append(f"[manifest] scaffold/MANIFEST.sha256 is missing {relative}")

    game_files: dict[str, Path] = {
        TEST_REL: game / TEST_REL,
        MANIFEST_REL: game / MANIFEST_REL,
    }
    for relative, path in game_files.items():
        if not path.is_file():
            errors.append(f"[hashes] game is missing {relative}")
            continue
        if path.is_symlink():
            errors.append(f"[hashes] game copy {relative} is a symlink; refusing to trust it")
            continue
        if relative not in manifest:
            continue
        actual = sha256_file(path)
        expected = manifest[relative]
        result["hashes"][relative] = actual
        if actual != expected:
            errors.append(
                f"[hashes] {relative} hash {actual} != scaffold manifest {expected}"
            )

    if errors:
        return result

    try:
        scaffold_manifest_doc = load_json(scaffold / MANIFEST_REL)
        spec = load_json(spec_path)
    except (OSError, ValueError) as exc:
        errors.append(f"[manifest] {exc}")
        return result

    entries, manifest_errors = loaded_manifest_entries(
        scaffold_manifest_doc, "scaffold/AC-MANIFEST.json"
    )
    errors.extend(manifest_errors)
    if manifest_errors:
        return result

    result["ids"] = [entry["id"] for entry in entries]

    source_text = (game / TEST_REL).read_text(encoding="utf-8")
    source_errors: list[str] = []
    for entry in entries:
        method = entry["test"]
        count = method_declarations(source_text, method)
        result["methods"][entry["id"]] = method
        if count != 1:
            source_errors.append(
                f"[methods] {entry['id']} method {method} appears {count} times in the hashed template (expected 1)"
            )
    errors.extend(source_errors)
    if source_errors:
        return result

    spec_ids: list[str] = []
    spec_acceptance = spec.get("acceptance")
    if not isinstance(spec_acceptance, list) or not spec_acceptance:
        errors.append("[spec] acceptance must be a non-empty array")
    else:
        manifest_means = {entry["id"]: entry["means"] for entry in entries}
        for index, item in enumerate(spec_acceptance):
            if not isinstance(item, dict):
                errors.append(f"[spec] acceptance[{index}] must be an object")
                continue
            ac_id = item.get("id")
            check = item.get("check")
            if not isinstance(ac_id, str) or not ac_id:
                errors.append(f"[spec] acceptance[{index}].id must be a non-empty string")
                continue
            if ac_id in spec_ids:
                errors.append(f"[spec] duplicate acceptance id {ac_id}")
            spec_ids.append(ac_id)
            if ac_id not in manifest_means:
                errors.append(f"[spec] {ac_id} has no AC-MANIFEST test method")
                continue
            if not isinstance(check, str) or not check:
                errors.append(f"[spec] {ac_id}.check must be a non-empty string")
            elif check != manifest_means[ac_id]:
                errors.append(
                    f"[spec] {ac_id} check {check!r} != AC-MANIFEST means {manifest_means[ac_id]!r}"
                )
        extra = sorted(set(spec_ids) - set(manifest_means))
        missing = sorted(set(manifest_means) - set(spec_ids))
        if missing:
            errors.append(f"[spec] AC-MANIFEST ids missing from spec: {', '.join(missing)}")
        if extra:
            errors.append(f"[spec] spec ids without a template method: {', '.join(extra)}")
    if errors:
        return result

    try:
        tree = ET.parse(xml_path)
    except (OSError, ET.ParseError) as exc:
        errors.append(f"[xml] cannot parse {xml_path}: {exc}")
        return result

    root = tree.getroot()
    if root.tag != "test-run":
        errors.append(f"[xml] root element is {root.tag!r}, expected 'test-run'")
        return result

    cases = test_case_cases(root)
    result["test_count"] = len(cases)
    result["passed_count"] = sum(1 for case in cases if case["result"] == "Passed")

    declared = root.get("testcasecount")
    try:
        declared_count = int(declared) if declared is not None else len(cases)
    except ValueError:
        errors.append(f"[xml] testcasecount {declared!r} is not an integer")
        declared_count = len(cases)
    if len(cases) == 0:
        errors.append("[zero-tests] PlayMode XML contains zero test cases")
    elif declared_count != len(cases):
        errors.append(f"[xml] testcasecount {declared_count} != {len(cases)} test-case elements")

    if root.get("result") != "Passed":
        errors.append(f"[ac-pass] test-run result is {root.get('result')!r}, expected 'Passed'")

    for entry in entries:
        method = entry["test"]
        matches = [case for case in cases if case_is_fixture(case, method)]
        if not matches:
            errors.append(f"[ac-pass] {entry['id']} ({method}) has no PlayMode test case")
            continue
        if len(matches) != 1:
            errors.append(
                f"[ac-pass] {entry['id']} ({method}) appears {len(matches)} times in the XML (expected 1)"
            )
        for case in matches:
            if case["result"] != "Passed":
                errors.append(
                    f"[ac-pass] {entry['id']} ({method}) result {case['result'] or 'missing'!r}, expected 'Passed'"
                )

    known_methods = {entry["test"] for entry in entries}
    for case in cases:
        if case["methodname"] not in known_methods and case["result"] != "Passed":
            errors.append(
                f"[ac-pass] unrelated PlayMode test {case['fullname'] or case['name']!r} result {case['result']!r}"
            )

    result["ok"] = not errors
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description="Hash-bound AC traceability checker.")
    parser.add_argument("--game", required=True, type=Path)
    parser.add_argument("--spec", required=True, type=Path)
    parser.add_argument("--xml", required=True, type=Path)
    parser.add_argument("--scaffold", required=True, type=Path)
    args = parser.parse_args()

    try:
        result = evaluate(args.game, args.spec, args.xml, args.scaffold)
    except (OSError, UnicodeDecodeError, ValueError) as exc:
        print(f"check_trace: FAIL [io] {exc}")
        return 2

    if result["ok"]:
        print(
            "check_trace: OK "
            f"ids={','.join(result['ids'])} tests={result['test_count']} "
            f"passed={result['passed_count']} hashes=scaffold/MANIFEST.sha256"
        )
        return 0

    print("check_trace: FAIL")
    for message in result["errors"]:
        print(f"  {message}")
    return 1


if __name__ == "__main__":
    sys.exit(main())
