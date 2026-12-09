#!/usr/bin/env python3
"""Stream an agent command into transcript.jsonl and detect stalls.

Detectors: output-gap (default 120 s), nonzero exit code, and repeated identical
output lines (a repeat-command heuristic).  Runs with the already-controlled
environment supplied by trial.sh; the child inherits only that environment.
"""
import argparse
import datetime
import json
import os
import pathlib
import shutil
import subprocess
import sys
import threading
import time


def iso_now():
    return datetime.datetime.now(datetime.timezone.utc).isoformat()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--command", required=True)
    parser.add_argument("--cwd", required=True)
    parser.add_argument("--transcript", required=True)
    parser.add_argument("--stalls", required=True)
    parser.add_argument("--exit-file", required=True)
    parser.add_argument("--gap-seconds", type=float, default=120.0)
    parser.add_argument("--network", choices=["model", "isolated"], default="model")
    parser.add_argument("--trial-mode", default="docs-only")
    args = parser.parse_args()

    transcript = pathlib.Path(args.transcript)
    stalls_path = pathlib.Path(args.stalls)
    exit_path = pathlib.Path(args.exit_file)
    transcript.parent.mkdir(parents=True, exist_ok=True)
    stalls_path.parent.mkdir(parents=True, exist_ok=True)

    lock = threading.Lock()
    state = {
        "last_output": time.monotonic(),
        "gap_flagged": False,
        "stall_ids": [],
        "stalls": [],
        "lines": [],
    }

    def emit(event):
        with lock:
            with transcript.open("a") as handle:
                handle.write(json.dumps(event, ensure_ascii=False) + "\n")
                handle.flush()

    def add_stall(stall_type, **fields):
        with lock:
            stall_id = f"STALL-{len(state['stalls']) + 1}"
            stall = {"id": stall_id, "type": stall_type, **fields}
            state["stalls"].append(stall)
            state["stall_ids"].append(stall_id)
            with transcript.open("a") as handle:
                handle.write(
                    json.dumps(
                        {"ts": iso_now(), "event": "agent_stall", **stall},
                        ensure_ascii=False,
                    )
                    + "\n"
                )
                handle.flush()

    command = ["bash", "-c", args.command]
    effective_network = "model-egress-allowed"
    if args.network == "isolated":
        unshare = shutil.which("unshare")
        usable = False
        if unshare:
            probe = subprocess.run(
                [unshare, "-Urn", "true"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
            )
            usable = probe.returncode == 0
        if usable:
            command = [
                unshare,
                "-Urn",
                "sh",
                "-c",
                'ip link set lo up 2>/dev/null; exec "$@"',
                "sh",
                "bash",
                "-c",
                args.command,
            ]
            effective_network = "isolated-loopback-only"
        else:
            effective_network = "isolated-unavailable-model-egress-allowed"

    emit(
        {
            "ts": iso_now(),
            "event": "agent_start",
            "mode": args.trial_mode,
            "command": args.command,
            "cwd": args.cwd,
            "network": effective_network,
            "env_keys": sorted(os.environ.keys()),
            "gap_seconds": args.gap_seconds,
        }
    )

    started = time.monotonic()
    try:
        process = subprocess.Popen(
            command,
            cwd=args.cwd,
            env=os.environ.copy(),
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            bufsize=1,
        )
    except Exception as exc:  # noqa: BLE001 - recorded as an agent failure
        add_stall("exit-code", exit=127, error=f"spawn failed: {exc}")
        emit(
            {
                "ts": iso_now(),
                "event": "agent_end",
                "mode": args.trial_mode,
                "exit": 127,
                "duration_ms": int((time.monotonic() - started) * 1000),
                "network": effective_network,
            }
        )
        exit_path.write_text("127\n")
        stalls_path.write_text(
            json.dumps(
                {
                    "detector": "output-gap",
                    "gap_seconds": args.gap_seconds,
                    "complete": True,
                    "mode": args.trial_mode,
                    "agent_exit": 127,
                    "network": effective_network,
                    "stall_ids": state["stall_ids"],
                    "stalls": state["stalls"],
                },
                indent=2,
            )
            + "\n"
        )
        return 0

    def pump(stream, name):
        try:
            for line in iter(stream.readline, ""):
                text = line.rstrip("\n")
                now = time.monotonic()
                with lock:
                    state["last_output"] = now
                    state["gap_flagged"] = False
                    state["lines"].append(text)
                    with transcript.open("a") as handle:
                        handle.write(
                            json.dumps(
                                {"ts": iso_now(), "event": name, "line": text[:4000]},
                                ensure_ascii=False,
                            )
                            + "\n"
                        )
                        handle.flush()
        finally:
            stream.close()

    threads = [
        threading.Thread(target=pump, args=(process.stdout, "stdout"), daemon=True),
        threading.Thread(target=pump, args=(process.stderr, "stderr"), daemon=True),
    ]
    for thread in threads:
        thread.start()

    while process.poll() is None:
        time.sleep(0.2)
        now = time.monotonic()
        with lock:
            elapsed = now - state["last_output"]
            if elapsed >= args.gap_seconds and not state["gap_flagged"]:
                state["gap_flagged"] = True
                gap_seconds = round(elapsed, 2)
                stall_id = f"STALL-{len(state['stalls']) + 1}"
                stall = {
                    "id": stall_id,
                    "type": "output-gap",
                    "gap_seconds": gap_seconds,
                    "threshold_seconds": args.gap_seconds,
                }
                state["stalls"].append(stall)
                state["stall_ids"].append(stall_id)
                with transcript.open("a") as handle:
                    handle.write(
                        json.dumps(
                            {"ts": iso_now(), "event": "agent_stall", **stall},
                            ensure_ascii=False,
                        )
                        + "\n"
                    )
                    handle.flush()

    exit_code = process.wait()
    for thread in threads:
        thread.join(timeout=5)

    now = time.monotonic()
    with lock:
        if now - state["last_output"] >= args.gap_seconds and not state["gap_flagged"]:
            state["gap_flagged"] = True
            gap_seconds = round(now - state["last_output"], 2)
            stall_id = f"STALL-{len(state['stalls']) + 1}"
            stall = {
                "id": stall_id,
                "type": "output-gap",
                "gap_seconds": gap_seconds,
                "threshold_seconds": args.gap_seconds,
                "at_exit": True,
            }
            state["stalls"].append(stall)
            state["stall_ids"].append(stall_id)
            with transcript.open("a") as handle:
                handle.write(
                    json.dumps(
                        {"ts": iso_now(), "event": "agent_stall", **stall},
                        ensure_ascii=False,
                    )
                    + "\n"
                )

    if exit_code != 0:
        add_stall("exit-code", exit=exit_code)

    with lock:
        lines = list(state["lines"])
    repeated = None
    run_line, run_count = None, 0
    for line in lines:
        if line.strip() and line == run_line:
            run_count += 1
        else:
            run_line, run_count = line, 1
        if run_count >= 3 and line.strip():
            repeated = {"line": line[:500], "count": run_count}
    if repeated:
        add_stall("repeat-command", **repeated)

    duration_ms = int((time.monotonic() - started) * 1000)
    emit(
        {
            "ts": iso_now(),
            "event": "agent_end",
            "mode": args.trial_mode,
            "exit": exit_code,
            "duration_ms": duration_ms,
            "network": effective_network,
            "stall_ids": state["stall_ids"],
        }
    )

    with lock:
        stalls = list(state["stalls"])
        stall_ids = list(state["stall_ids"])
    stalls_path.write_text(
        json.dumps(
            {
                "detector": "output-gap",
                "gap_seconds": args.gap_seconds,
                "complete": True,
                "mode": args.trial_mode,
                "agent_exit": exit_code,
                "network": effective_network,
                "stall_ids": stall_ids,
                "stalls": stalls,
            },
            indent=2,
        )
        + "\n"
    )
    exit_path.write_text(f"{exit_code}\n")
    print(f"agent_exit={exit_code} stall_ids={stall_ids}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
