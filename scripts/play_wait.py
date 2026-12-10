#!/usr/bin/env python3
"""Wait for a RunProbe JSON document to reach a named state.

The standalone player writes RunProbe JSON atomically once per second (and on
quit), so a state wait is a poll on that document rather than a fixed sleep.
This is deliberately independent of screenshots: a capture is only accepted
after the probe reports the matching state.

Usage:
  play_wait.py --probe games/<slug>/evidence/play/runprobe-live.json \
      --state Playing [--timeout 10] [--min-play-entries 1] [--min-run-serial 1]
      [--expect-width 1920 --expect-height 1080] [--final] [--json-out FILE]

Exit 0 when matched (prints the probe document); exit 3 on timeout (prints the
last observed state to stderr).
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import time


def read_doc(path):
    try:
        with open(path, "r", encoding="utf-8") as handle:
            return json.load(handle)
    except (FileNotFoundError, json.JSONDecodeError, OSError):
        return None


def matches(doc, args):
    if not isinstance(doc, dict):
        return False
    if doc.get("state") != args.state:
        return False
    if args.final and not doc.get("final"):
        return False
    if args.min_play_entries is not None and int(doc.get("play_entries", -1)) < args.min_play_entries:
        return False
    if args.min_run_serial is not None and int(doc.get("run_serial", -1)) < args.min_run_serial:
        return False
    resolution = doc.get("resolution") or {}
    if args.expect_width is not None and int(resolution.get("width", -1)) != args.expect_width:
        return False
    if args.expect_height is not None and int(resolution.get("height", -1)) != args.expect_height:
        return False
    if args.expect_windowed and "fullscreen" in str(resolution.get("mode", "")).lower():
        return False
    return True


def summary(doc):
    if not isinstance(doc, dict):
        return {"state": None}
    return {
        "state": doc.get("state"),
        "play_entries": doc.get("play_entries"),
        "run_serial": doc.get("run_serial"),
        "resolution": doc.get("resolution"),
        "written_at_utc": doc.get("written_at_utc"),
        "final": doc.get("final"),
    }


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--probe", required=True)
    parser.add_argument("--state", required=True, choices=["Title", "Playing", "Won", "Lost"])
    parser.add_argument("--timeout", type=float, default=10.0)
    parser.add_argument("--poll", type=float, default=0.1)
    parser.add_argument("--min-play-entries", type=int)
    parser.add_argument("--min-run-serial", type=int)
    parser.add_argument("--expect-width", type=int)
    parser.add_argument("--expect-height", type=int)
    parser.add_argument("--expect-windowed", action="store_true")
    parser.add_argument("--final", action="store_true")
    parser.add_argument("--json-out")
    args = parser.parse_args(argv)

    deadline = time.time() + args.timeout
    last = None
    while time.time() < deadline:
        doc = read_doc(args.probe)
        if doc is not None:
            last = doc
            if matches(doc, args):
                if args.json_out:
                    os.makedirs(os.path.dirname(os.path.abspath(args.json_out)), exist_ok=True)
                    with open(args.json_out, "w", encoding="utf-8") as handle:
                        json.dump(doc, handle, indent=2, sort_keys=True)
                        handle.write("\n")
                print(json.dumps(summary(doc)))
                return 0
        time.sleep(args.poll)

    print(
        json.dumps(
            {
                "ok": False,
                "expected_state": args.state,
                "timeout_seconds": args.timeout,
                "last": summary(last),
                "probe": os.path.abspath(args.probe),
            }
        ),
        file=sys.stderr,
    )
    return 3


if __name__ == "__main__":
    sys.exit(main())
