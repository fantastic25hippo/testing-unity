#!/usr/bin/env python3
"""check_spec.py - schema + acceptance + root/game provenance for specs/<slug>.json.

The game-side file (and any game-side digest) is provenance, never an authority:
the checker recomputes sha256(root spec) and sha256(game spec) itself and
requires them to match. A missing `target_platform` is rejected by name.

`specs/pilot0.json` is the historical Pilot 0 brief. Its AC1-AC7 meanings
diverge from AC-MANIFEST and `make new` refuses it, so invoking this checker on
that exact tracked file prints SKIP (exit 0) with the reason. Any other spec is
validated normally.

Usage:
  scripts/check_spec.py --spec specs/<slug>.json --game GAMES/<slug>

Exit codes: 0 pass (or explicit historical SKIP), 1 named gate failure,
2 usage/IO error.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
sys.dont_write_bytecode = True
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]
SPEC_SCHEMA = REPO_ROOT / "unity/schemas/spec.schema.json"
VERSIONS = REPO_ROOT / "unity/versions.env"
AC_MANIFEST = REPO_ROOT / "scaffold/Assets/Tests/PlayMode/AC-MANIFEST.json"
HISTORICAL_PILOT0 = REPO_ROOT / "specs/pilot0.json"


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def json_type_matches(value: object, kind: str) -> bool:
    if kind == "object":
        return isinstance(value, dict)
    if kind == "array":
        return isinstance(value, list)
    if kind == "string":
        return isinstance(value, str)
    if kind == "integer":
        return isinstance(value, int) and not isinstance(value, bool)
    if kind == "number":
        return isinstance(value, (int, float)) and not isinstance(value, bool)
    if kind == "boolean":
        return isinstance(value, bool)
    if kind == "null":
        return value is None
    return False


def validate_instance(instance: object, schema: object, path: str = "$") -> list[str]:
    """Small draft-07 subset validator (no external dependency)."""
    errors: list[str] = []
    if not isinstance(schema, dict):
        return [f"{path}: schema node is not an object"]

    if "const" in schema and instance != schema["const"]:
        errors.append(f"{path}: {instance!r} != const {schema['const']!r}")
    if "enum" in schema and instance not in schema["enum"]:
        errors.append(f"{path}: {instance!r} not in enum {schema['enum']!r}")

    declared = schema.get("type")
    if declared is not None:
        kinds = declared if isinstance(declared, list) else [declared]
        if not any(json_type_matches(instance, kind) for kind in kinds):
            errors.append(f"{path}: expected type {declared!r}, got {type(instance).__name__}")
            return errors

    if isinstance(instance, dict):
        required = schema.get("required")
        if isinstance(required, list):
            for key in required:
                if key not in instance:
                    errors.append(f"{path}: missing required property {key!r}")
        properties = schema.get("properties")
        if isinstance(properties, dict):
            for key, value in instance.items():
                if key in properties:
                    errors.extend(validate_instance(value, properties[key], f"{path}.{key}"))
                else:
                    additional = schema.get("additionalProperties", True)
                    if additional is False:
                        errors.append(f"{path}: unexpected property {key!r}")
                    elif isinstance(additional, dict):
                        errors.extend(validate_instance(value, additional, f"{path}.{key}"))
        elif schema.get("additionalProperties") is False and instance:
            for key in instance:
                errors.append(f"{path}: unexpected property {key!r}")

    if isinstance(instance, list):
        min_items = schema.get("minItems")
        if isinstance(min_items, int) and len(instance) < min_items:
            errors.append(f"{path}: has {len(instance)} items, minimum {min_items}")
        max_items = schema.get("maxItems")
        if isinstance(max_items, int) and len(instance) > max_items:
            errors.append(f"{path}: has {len(instance)} items, maximum {max_items}")
        if schema.get("uniqueItems") is True:
            seen: set[str] = set()
            for index, value in enumerate(instance):
                key = json.dumps(value, sort_keys=True, separators=(",", ":"))
                if key in seen:
                    errors.append(f"{path}[{index}]: duplicate item")
                seen.add(key)
        items = schema.get("items")
        if isinstance(items, dict):
            for index, value in enumerate(instance):
                errors.extend(validate_instance(value, items, f"{path}[{index}]"))

    if isinstance(instance, str):
        min_length = schema.get("minLength")
        if isinstance(min_length, int) and len(instance) < min_length:
            errors.append(f"{path}: length {len(instance)} < {min_length}")
        max_length = schema.get("maxLength")
        if isinstance(max_length, int) and len(instance) > max_length:
            errors.append(f"{path}: length {len(instance)} > {max_length}")
        pattern = schema.get("pattern")
        if isinstance(pattern, str) and re.search(pattern, instance) is None:
            errors.append(f"{path}: {instance!r} does not match {pattern!r}")

    if isinstance(instance, (int, float)) and not isinstance(instance, bool):
        minimum = schema.get("minimum")
        if isinstance(minimum, (int, float)) and instance < minimum:
            errors.append(f"{path}: {instance} < minimum {minimum}")
        maximum = schema.get("maximum")
        if isinstance(maximum, (int, float)) and instance > maximum:
            errors.append(f"{path}: {instance} > maximum {maximum}")

    return errors


def load_versions(path: Path) -> dict[str, str]:
    values: dict[str, str] = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        values[key.strip()] = value.strip()
    return values


def spec_acceptance_map(spec: dict) -> dict[str, str]:
    mapping: dict[str, str] = {}
    for item in spec.get("acceptance") or []:
        if isinstance(item, dict) and isinstance(item.get("id"), str) and isinstance(item.get("check"), str):
            mapping[item["id"]] = item["check"]
    return mapping


def manifest_acceptance_map() -> tuple[dict[str, str], list[str]]:
    errors: list[str] = []
    try:
        document = json.loads(AC_MANIFEST.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        return {}, [f"[manifest] cannot read {AC_MANIFEST}: {exc}"]
    entries = document.get("acceptance") if isinstance(document, dict) else None
    if not isinstance(entries, list):
        return {}, ["[manifest] scaffold AC-MANIFEST.json has no acceptance array"]
    mapping: dict[str, str] = {}
    for entry in entries:
        if not isinstance(entry, dict) or not isinstance(entry.get("id"), str) or not isinstance(entry.get("means"), str):
            errors.append("[manifest] malformed scaffold AC-MANIFEST.json entry")
            continue
        mapping[entry["id"]] = entry["means"]
    return mapping, errors


def historical_pilot0(spec_path: Path, spec: dict) -> bool:
    """Only the exact tracked pilot0 file is exempt, and only while it still diverges."""
    try:
        same_file = spec_path.resolve() == HISTORICAL_PILOT0.resolve()
    except OSError:
        return False
    if not same_file or spec.get("slug") != "pilot0":
        return False
    manifest, errors = manifest_acceptance_map()
    if errors or not manifest:
        return False
    return spec_acceptance_map(spec) != manifest


def evaluate(spec_path: Path, game: Path) -> dict:
    errors: list[str] = []
    warnings: list[str] = []
    result: dict = {
        "ok": False,
        "errors": errors,
        "warnings": warnings,
        "slug": None,
        "spec_sha256": None,
        "game_sha256": None,
        "game_sidecar": None,
        "ids": [],
    }

    if not spec_path.is_file():
        errors.append(f"[io] spec does not exist: {spec_path}")
        return result
    if spec_path.is_symlink():
        errors.append(f"[io] spec {spec_path} is a symlink")
        return result

    try:
        spec = json.loads(spec_path.read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
        errors.append(f"[spec] cannot read JSON: {exc}")
        return result
    if not isinstance(spec, dict):
        errors.append("[spec] root must be a JSON object")
        return result

    result["slug"] = spec.get("slug")
    root_hash = sha256_file(spec_path)
    result["spec_sha256"] = root_hash

    if historical_pilot0(spec_path, spec):
        result["ok"] = True
        result["historical_skip"] = True
        result["reason"] = "pilot0 AC meanings diverge from AC-MANIFEST; make new refuses it"
        return result

    try:
        schema = json.loads(SPEC_SCHEMA.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        errors.append(f"[schema] cannot read {SPEC_SCHEMA}: {exc}")
        schema = None
    if schema is not None:
        for message in validate_instance(spec, schema):
            errors.append(f"[schema] {message}")

    if "target_platform" not in spec:
        errors.append("[target_platform] spec is missing target_platform")

    slug = spec.get("slug")
    if not isinstance(slug, str) or re.fullmatch(r"[a-z][a-z0-9-]{1,30}", slug) is None:
        errors.append(f"[spec] slug {slug!r} must match ^[a-z][a-z0-9-]{{1,30}}$")

    for field in ("title", "fantasy", "core_verb", "controls", "goal", "hazard", "hearts",
                  "win", "lose", "restart", "screens", "art", "audio", "non_goals", "done_when"):
        if field not in spec:
            errors.append(f"[brief] spec is missing {field}")
    for field in ("title", "fantasy", "core_verb", "goal", "hazard", "win", "lose",
                  "restart", "art", "audio", "done_when"):
        value = spec.get(field)
        if not isinstance(value, str) or not value.strip():
            errors.append(f"[brief] {field} must be a non-empty string")
    controls = spec.get("controls")
    if isinstance(controls, dict):
        for key in ("move", "start", "restart"):
            if not isinstance(controls.get(key), str) or not controls.get(key, "").strip():
                errors.append(f"[brief] controls.{key} must be a non-empty string")
    else:
        errors.append("[brief] controls must be an object with move/start/restart")
    screens = spec.get("screens")
    if not isinstance(screens, list) or len(screens) < 3 or any(not isinstance(item, str) or not item for item in screens):
        errors.append("[brief] screens must list at least three non-empty screen names")
    non_goals = spec.get("non_goals")
    if not isinstance(non_goals, list) or any(not isinstance(item, str) for item in non_goals):
        errors.append("[brief] non_goals must be an array of strings")
    hearts = spec.get("hearts")
    if not isinstance(hearts, int) or isinstance(hearts, bool) or hearts < 1:
        errors.append("[brief] hearts must be an integer >= 1")

    ids = spec.get("acceptance_ids")
    acceptance = spec.get("acceptance")
    if not isinstance(ids, list) or not ids:
        errors.append("[acceptance] acceptance_ids must be a non-empty array")
    if not isinstance(acceptance, list) or not acceptance:
        errors.append("[acceptance] acceptance must be a non-empty array")

    declared_ids: list[str] = []
    spec_map: dict[str, str] = {}
    if isinstance(ids, list):
        for index, ac_id in enumerate(ids):
            if not isinstance(ac_id, str) or ac_id.strip() == "":
                errors.append(f"[acceptance] acceptance_ids[{index}] must be a non-empty string")
                continue
            if ac_id in declared_ids:
                errors.append(f"[acceptance] duplicate acceptance id {ac_id}")
            declared_ids.append(ac_id)
    if isinstance(acceptance, list):
        for index, item in enumerate(acceptance):
            if not isinstance(item, dict):
                errors.append(f"[acceptance] acceptance[{index}] must be an object")
                continue
            ac_id = item.get("id")
            check = item.get("check")
            if not isinstance(ac_id, str) or not ac_id:
                errors.append(f"[acceptance] acceptance[{index}].id must be a non-empty string")
                continue
            if ac_id in spec_map:
                errors.append(f"[acceptance] duplicate acceptance entry {ac_id}")
            if not isinstance(check, str) or not check.strip():
                errors.append(f"[acceptance] {ac_id}.check must be a non-empty string")
                continue
            spec_map[ac_id] = check

    if sorted(spec_map) != sorted(declared_ids):
        missing = sorted(set(declared_ids) - set(spec_map))
        extra = sorted(set(spec_map) - set(declared_ids))
        if missing:
            errors.append(f"[acceptance] acceptance_ids without an entry: {', '.join(missing)}")
        if extra:
            errors.append(f"[acceptance] entries not listed in acceptance_ids: {', '.join(extra)}")

    manifest, manifest_errors = manifest_acceptance_map()
    errors.extend(manifest_errors)
    if manifest:
        if sorted(spec_map) != sorted(manifest):
            missing = sorted(set(manifest) - set(spec_map))
            extra = sorted(set(spec_map) - set(manifest))
            if missing:
                errors.append(f"[acceptance] AC-MANIFEST ids missing from spec: {', '.join(missing)}")
            if extra:
                errors.append(f"[acceptance] spec ids without an AC-MANIFEST method: {', '.join(extra)}")
        for ac_id, means in manifest.items():
            if ac_id in spec_map and spec_map[ac_id] != means:
                errors.append(f"[acceptance] {ac_id} check {spec_map[ac_id]!r} != AC-MANIFEST means {means!r}")

    target_fps = spec.get("target_fps")
    if target_fps not in (30, 60):
        errors.append(f"[target_fps] {target_fps!r} must be 30 or 60")

    resolution = spec.get("capture_resolution")
    if not isinstance(resolution, dict) or resolution.get("width") != 1920 or resolution.get("height") != 1080:
        errors.append("[capture_resolution] must be {width:1920,height:1080}")

    if spec.get("input_mode") != "InputSystem":
        errors.append(f"[input_mode] {spec.get('input_mode')!r} must be 'InputSystem'")

    environment = spec.get("acceptance_environment")
    try:
        versions = load_versions(VERSIONS)
        build_target = versions.get("BUILD_TARGET")
    except (OSError, UnicodeDecodeError) as exc:
        build_target = None
        errors.append(f"[target_platform] cannot read {VERSIONS}: {exc}")
    if build_target and spec.get("target_platform") != build_target:
        errors.append(
            f"[target_platform] {spec.get('target_platform')!r} != versions.env BUILD_TARGET {build_target!r}"
        )
    if environment != "StandaloneLinux64":
        errors.append(f"[acceptance_environment] {environment!r} must be 'StandaloneLinux64'")

    artifact = spec.get("artifact")
    if not isinstance(artifact, str) or not artifact:
        errors.append(f"[artifact] {artifact!r} must be a non-empty string")
    else:
        if artifact.startswith("/") or "\\" in artifact:
            errors.append(f"[artifact] {artifact!r} must be a repo-relative POSIX path")
        parts = artifact.split("/")
        if any(part in ("", ".", "..") for part in parts):
            errors.append(f"[artifact] {artifact!r} must not contain empty, '.', or '..' segments")
        if parts[0] != "Builds":
            errors.append(f"[artifact] {artifact!r} must live under Builds/")

    if not game.is_dir():
        errors.append(f"[game-spec] game directory does not exist: {game}")
    else:
        game_spec = game / "spec.json"
        if not game_spec.is_file():
            errors.append(f"[game-spec] missing {game_spec}")
        elif game_spec.is_symlink():
            errors.append(f"[game-spec] {game_spec} is a symlink")
        else:
            game_hash = sha256_file(game_spec)
            result["game_sha256"] = game_hash
            if game_hash != root_hash:
                errors.append(
                    f"[game-spec] game spec sha256 {game_hash} != root spec sha256 {root_hash}"
                )
            sidecar = game / "spec.sha256"
            if sidecar.is_file() and not sidecar.is_symlink():
                try:
                    token = sidecar.read_text(encoding="utf-8").split()
                    result["game_sidecar"] = token[0] if token else None
                except (OSError, UnicodeDecodeError):
                    result["game_sidecar"] = "unreadable"
                # Provenance only: never used for pass/fail.

    result["ok"] = not errors
    result["ids"] = sorted(spec_map)
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description="Spec schema, AC and root/game provenance checker.")
    parser.add_argument("--spec", required=True, type=Path)
    parser.add_argument("--game", required=True, type=Path)
    args = parser.parse_args()

    try:
        result = evaluate(args.spec, args.game)
    except (OSError, UnicodeDecodeError, ValueError) as exc:
        print(f"check_spec: FAIL [io] {exc}")
        return 2

    if result.get("historical_skip"):
        print(
            "check_spec: SKIP historical specs/pilot0.json "
            f"sha256={result['spec_sha256']} reason={result['reason']}"
        )
        return 0

    if result["ok"]:
        print(
            "check_spec: OK "
            f"slug={result['slug']} ids={','.join(result['ids'])} "
            f"spec_sha256={result['spec_sha256']} game_sha256={result['game_sha256']}"
        )
        return 0

    print("check_spec: FAIL")
    for message in result["errors"]:
        print(f"  {message}")
    return 1


if __name__ == "__main__":
    sys.exit(main())
