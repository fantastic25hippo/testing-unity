#!/usr/bin/env python3
"""check_quality.py - rubric template/schema + acceptance coverage.

Validates `unity/templates/quality.json` (or a game's copy) against
`unity/schemas/quality.schema.json` and proves the rubric's acceptance array
covers the spec's AC ids exactly. Hard gates and 0-4 anchors are structural
requirements.

Critic agreement (blind critic mean >=3.0/4, no dimension <2) belongs to Phase 5
`make accept` decision-making, not to this structural checker, so this script
does not read `evidence/agreement.json` and does not require one.

Usage:
  scripts/check_quality.py --quality unity/templates/quality.json --spec specs/<slug>.json

Exit codes: 0 pass, 1 named gate failure, 2 usage/IO error.
"""

from __future__ import annotations

import argparse
import json
import sys
sys.dont_write_bytecode = True
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parent
QUALITY_SCHEMA = REPO_ROOT / "unity/schemas/quality.schema.json"

sys.path.insert(0, str(SCRIPT_DIR))
from check_spec import validate_instance  # noqa: E402

REQUIRED_HARD_GATES = {
    "acceptance_ids_all_pass",
    "runtime_60s_at_target_fps",
    "build_p95_within_target",
    "six_native_1920x1080_state_captures",
    "clip_20s",
    "exactly_one_play_entry",
}


def load_object(path: Path, label: str) -> tuple[dict | None, list[str]]:
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
        return None, [f"[{label}] cannot read JSON {path}: {exc}"]
    if not isinstance(document, dict):
        return None, [f"[{label}] {path} must contain a JSON object"]
    return document, []


def spec_ids(spec: dict) -> tuple[list[str], list[str]]:
    errors: list[str] = []
    ids = spec.get("acceptance_ids")
    if not isinstance(ids, list) or not ids:
        return [], ["[spec] acceptance_ids must be a non-empty array"]
    values: list[str] = []
    for index, value in enumerate(ids):
        if not isinstance(value, str) or not value:
            errors.append(f"[spec] acceptance_ids[{index}] must be a non-empty string")
            continue
        if value in values:
            errors.append(f"[spec] duplicate acceptance id {value}")
        values.append(value)
    return values, errors


def evaluate(quality_path: Path, spec_path: Path) -> dict:
    errors: list[str] = []
    result: dict = {
        "ok": False,
        "errors": errors,
        "ids": [],
        "dimensions": [],
        "hard_gates": [],
        "critic_agreement_required": False,
    }

    quality, quality_errors = load_object(quality_path, "quality")
    errors.extend(quality_errors)
    if quality is None:
        return result

    schema, schema_errors = load_object(QUALITY_SCHEMA, "schema")
    errors.extend(schema_errors)
    if schema is not None:
        for message in validate_instance(quality, schema):
            errors.append(f"[schema] {message}")

    hard_gates = quality.get("hard_gates")
    if isinstance(hard_gates, list):
        result["hard_gates"] = [gate for gate in hard_gates if isinstance(gate, str)]
        missing = sorted(REQUIRED_HARD_GATES - set(result["hard_gates"]))
        if missing:
            errors.append(f"[hard-gates] missing required gates: {', '.join(missing)}")
    else:
        errors.append("[hard-gates] hard_gates must be an array")

    dimensions = quality.get("dimensions")
    if isinstance(dimensions, list):
        seen: set[str] = set()
        for index, dimension in enumerate(dimensions):
            if not isinstance(dimension, dict):
                errors.append(f"[dimensions] dimensions[{index}] must be an object")
                continue
            dim_id = dimension.get("id")
            anchors = dimension.get("anchors")
            if not isinstance(dim_id, str) or not dim_id:
                errors.append(f"[dimensions] dimensions[{index}].id must be a non-empty string")
            else:
                if dim_id in seen:
                    errors.append(f"[dimensions] duplicate dimension id {dim_id}")
                seen.add(dim_id)
                result["dimensions"].append(dim_id)
            if not isinstance(anchors, list) or len(anchors) != 5:
                errors.append(
                    f"[dimensions] {dim_id or index}: anchors must be exactly 5 strings (0-4)"
                )
            elif any(not isinstance(anchor, str) or not anchor.strip() for anchor in anchors):
                errors.append(f"[dimensions] {dim_id or index}: every anchor must be non-empty")
    else:
        errors.append("[dimensions] dimensions must be an array")

    spec, spec_errors = load_object(spec_path, "spec")
    errors.extend(spec_errors)
    if spec is None:
        return result

    ids, id_errors = spec_ids(spec)
    errors.extend(id_errors)
    result["ids"] = sorted(ids)

    rubric_ids = quality.get("acceptance")
    if not isinstance(rubric_ids, list) or not rubric_ids:
        errors.append("[acceptance] quality acceptance must be a non-empty array")
    else:
        rubric_values = [value for value in rubric_ids if isinstance(value, str)]
        if len(rubric_values) != len(rubric_ids):
            errors.append("[acceptance] quality acceptance entries must be strings")
        rubric_set = set(rubric_values)
        spec_set = set(ids)
        missing = sorted(spec_set - rubric_set)
        extra = sorted(rubric_set - spec_set)
        if missing:
            errors.append(f"[acceptance] quality rubric does not cover spec ids: {', '.join(missing)}")
        if extra:
            errors.append(f"[acceptance] quality rubric lists ids outside the spec: {', '.join(extra)}")

    result["ok"] = not errors
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description="Quality rubric schema and AC coverage checker.")
    parser.add_argument("--quality", required=True, type=Path)
    parser.add_argument("--spec", required=True, type=Path)
    args = parser.parse_args()

    try:
        result = evaluate(args.quality, args.spec)
    except (OSError, UnicodeDecodeError, ValueError) as exc:
        print(f"check_quality: FAIL [io] {exc}")
        return 2

    if result["ok"]:
        print(
            "check_quality: OK "
            f"ids={','.join(result['ids'])} dimensions={','.join(result['dimensions'])} "
            "critic_agreement=not-required-phase5"
        )
        return 0

    print("check_quality: FAIL")
    for message in result["errors"]:
        print(f"  {message}")
    return 1


if __name__ == "__main__":
    sys.exit(main())
