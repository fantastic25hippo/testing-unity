#!/usr/bin/env python3
"""Validate native still captures and a clip; write hash manifests.

Acceptance stills must be exactly the declared native resolution (1920x1080 for
Phase 2.2), must not repeat each other, and the clip must be the same resolution
and at least the declared duration.  Hashes make the evidence bindable.

Usage:
  capture_report.py png --file captures/title.png --width 1920 --height 1080
  capture_report.py clip --file clip.mp4 --width 1920 --height 1080 --min-duration 20.0
  capture_report.py manifest --dir captures --states title,play,win,restart_play,lose,restart \
      --clip clip.mp4 --width 1920 --height 1080 --min-clip 20.0 --out captures.json \
      [--failure-code S3] [--failure-reason "..."]

`manifest` always writes the JSON report; it exits 0 only when every required
still is present, native, unique, and the clip is native and long enough.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import subprocess
import sys
import time

try:
    from PIL import Image
    import numpy as np
except Exception as exc:  # pragma: no cover - environment guard
    print(f"capture_report: dependency unavailable: {exc}", file=sys.stderr)
    raise SystemExit(2)


DEFAULT_STATES = ["title", "play", "win", "restart_play", "lose", "restart"]


def sha256_file(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def png_report(path, width, height):
    result = {
        "path": os.path.abspath(path),
        "present": os.path.exists(path),
        "valid": False,
        "issues": [],
    }
    if not result["present"]:
        result["issues"].append("missing")
        return result
    try:
        with Image.open(path) as image:
            result["format"] = image.format
            if image.format != "PNG":
                result["issues"].append(f"format {image.format!r} is not PNG")
            result["width"] = image.width
            result["height"] = image.height
            result["mode"] = image.mode
            rgb = image.convert("RGB")
            luminance = np.asarray(rgb.convert("L"), dtype=np.float32)
            result["luminance_mean"] = round(float(luminance.mean()), 4)
            result["luminance_stddev"] = round(float(luminance.std()), 4)
            result["uniform"] = bool(float(luminance.std()) < 0.01)
            result["stddev"] = result["luminance_stddev"]
            result["unique_colors"] = int(len(np.unique(np.asarray(rgb).reshape(-1, 3), axis=0)))
    except Exception as exc:
        result["issues"].append(f"unreadable: {exc}")
        return result
    result["bytes"] = os.path.getsize(path)
    result["sha256"] = sha256_file(path)
    if result["width"] != width or result["height"] != height:
        result["issues"].append(f"resolution {result['width']}x{result['height']} != {width}x{height}")
    if result["bytes"] <= 0:
        result["issues"].append("empty file")
    result["valid"] = not result["issues"]
    return result


def clip_report(path, width, height, min_duration):
    result = {
        "path": os.path.abspath(path),
        "present": os.path.exists(path),
        "valid": False,
        "issues": [],
        "min_duration_seconds": min_duration,
    }
    if not result["present"]:
        result["issues"].append("missing")
        return result
    result["bytes"] = os.path.getsize(path)
    result["sha256"] = sha256_file(path)
    try:
        process = subprocess.run(
            [
                "ffprobe",
                "-v",
                "error",
                "-show_streams",
                "-show_format",
                "-of",
                "json",
                path,
            ],
            capture_output=True,
            text=True,
            check=False,
        )
    except FileNotFoundError:
        result["issues"].append("ffprobe missing")
        return result
    if process.returncode != 0:
        result["issues"].append(f"ffprobe failed: {process.stderr.strip()[:200]}")
        return result
    try:
        payload = json.loads(process.stdout)
    except json.JSONDecodeError as exc:
        result["issues"].append(f"ffprobe JSON invalid: {exc}")
        return result

    streams = payload.get("streams") or []
    video = next((stream for stream in streams if stream.get("codec_type") == "video"), None)
    if video is None:
        result["issues"].append("no video stream")
        return result
    result["width"] = int(video.get("width", 0))
    result["height"] = int(video.get("height", 0))
    result["codec"] = video.get("codec_name")
    result["frames"] = int(video.get("nb_frames", 0)) if str(video.get("nb_frames", "")).isdigit() else None
    duration = (payload.get("format") or {}).get("duration")
    try:
        duration = float(duration)
    except (TypeError, ValueError):
        duration = None
    if duration is None:
        avg = video.get("avg_frame_rate") or "0/1"
        try:
            num, den = (int(part) for part in avg.split("/"))
            if den and video.get("nb_frames"):
                duration = float(video["nb_frames"]) * den / num
        except Exception:
            duration = None
    result["duration_seconds"] = round(duration, 3) if duration is not None else None
    result["avg_frame_rate"] = video.get("avg_frame_rate")
    avg_fps = None
    try:
        avg_num, avg_den = (int(part) for part in str(result["avg_frame_rate"] or "0/1").split("/"))
        if avg_den:
            avg_fps = avg_num / avg_den
    except Exception:
        avg_fps = None
    result["avg_fps"] = round(avg_fps, 3) if avg_fps is not None else None
    frame_rate_ok = bool(avg_fps is not None and avg_fps >= 30.0)
    if result["frames"] is not None and duration is not None:
        frame_rate_ok = frame_rate_ok or bool(result["frames"] >= duration * 30.0)
    result["frame_rate_ok"] = frame_rate_ok
    if result["width"] != width or result["height"] != height:
        result["issues"].append(f"resolution {result['width']}x{result['height']} != {width}x{height}")
    if duration is None:
        result["issues"].append("duration unknown")
    elif duration < min_duration:
        result["issues"].append(f"duration {duration:.2f}s < {min_duration:.2f}s")
    if not frame_rate_ok:
        result["issues"].append(
            f"frame rate gate failed: frames={result['frames']} duration={result['duration_seconds']} avg_fps={result['avg_fps']}"
        )
    result["valid"] = not result["issues"]
    return result


def cmd_png(args):
    report = png_report(args.file, args.width, args.height)
    print(json.dumps(report, indent=2, sort_keys=True))
    return 0 if report["valid"] else 1


def cmd_clip(args):
    report = clip_report(args.file, args.width, args.height, args.min_duration)
    print(json.dumps(report, indent=2, sort_keys=True))
    return 0 if report["valid"] else 1


def cmd_manifest(args):
    states = [state.strip() for state in args.states.split(",") if state.strip()]
    report = {
        "schema": 1,
        "generated_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "required": {
            "width": args.width,
            "height": args.height,
            "states": states,
            "clip_min_duration_seconds": args.min_clip,
        },
        "captures": [],
        "clip": None,
        "checks": {},
        "passed": False,
    }
    for state in states:
        path = os.path.join(args.dir, state + ".png")
        entry = png_report(path, args.width, args.height)
        entry["state"] = state
        entry["name"] = state
        report["captures"].append(entry)

    present = [entry for entry in report["captures"] if entry["present"]]
    all_present = len(present) == len(report["captures"])
    all_native = all(entry.get("width") == args.width and entry.get("height") == args.height for entry in present)
    all_valid = all(entry["valid"] for entry in present)
    groups = {}
    for entry in present:
        groups.setdefault(entry["sha256"], []).append(entry["state"])
    duplicates = [
        {"sha256": digest, "states": names}
        for digest, names in groups.items()
        if len(names) > 1
    ]

    if args.clip:
        report["clip"] = clip_report(args.clip, args.width, args.height, args.min_clip)
        clip_ok = report["clip"]["valid"]
    else:
        report["clip"] = {"path": None, "present": False, "valid": False, "issues": ["not requested"]}
        clip_ok = False

    report["checks"] = {
        "all_states_present": all_present,
        "missing_states": [entry["state"] for entry in report["captures"] if not entry["present"]],
        "all_native": all_native,
        "all_valid": all_valid,
        "duplicate_groups": duplicates,
        "no_duplicates": not duplicates,
        "clip_valid": clip_ok,
    }
    report["passed"] = bool(all_present and all_native and all_valid and not duplicates and clip_ok)
    if args.failure_code:
        report["failure"] = {
            "code": args.failure_code,
            "reason": args.failure_reason or "",
        }
        report["passed"] = False
    elif not report["passed"]:
        report["failure"] = {
            "code": "S3",
            "reason": "native capture set incomplete or invalid",
        }

    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    with open(args.out, "w", encoding="utf-8") as handle:
        json.dump(report, handle, indent=2, sort_keys=True)
        handle.write("\n")
    print(json.dumps({"passed": report["passed"], "out": os.path.abspath(args.out), "checks": report["checks"]}))
    return 0 if report["passed"] else 1


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="command", required=True)

    p = sub.add_parser("png", help="validate one native still")
    p.add_argument("--file", required=True)
    p.add_argument("--width", type=int, required=True)
    p.add_argument("--height", type=int, required=True)
    p.set_defaults(func=cmd_png)

    p = sub.add_parser("clip", help="validate one clip")
    p.add_argument("--file", required=True)
    p.add_argument("--width", type=int, required=True)
    p.add_argument("--height", type=int, required=True)
    p.add_argument("--min-duration", type=float, default=20.0)
    p.set_defaults(func=cmd_clip)

    p = sub.add_parser("manifest", help="validate the full capture set and write JSON")
    p.add_argument("--dir", required=True)
    p.add_argument("--states", default=",".join(DEFAULT_STATES))
    p.add_argument("--clip")
    p.add_argument("--width", type=int, default=1920)
    p.add_argument("--height", type=int, default=1080)
    p.add_argument("--min-clip", type=float, default=20.0)
    p.add_argument("--out", required=True)
    p.add_argument("--failure-code")
    p.add_argument("--failure-reason")
    p.set_defaults(func=cmd_manifest)

    args = parser.parse_args(argv)
    try:
        return args.func(args)
    except SystemExit:
        raise
    except Exception as exc:
        print(f"capture_report: failed: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
