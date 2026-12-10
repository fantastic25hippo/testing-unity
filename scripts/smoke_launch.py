#!/usr/bin/env python3
"""Launch, wait for, and close one standalone Unity player smoke run.

Agent C helper for scripts/smoke_player.sh. It launches the built player at
native 1920x1080 with a fresh nonce, parks the pointer, focuses the player
window, sends Space through XTEST (no -probe-autostart), waits the full
60-second play window, closes the window gracefully, and writes
$GAME/evidence/smoke/runN.meta.json.

Usage (one run):
  smoke_launch.py run --artifact Builds/fixture.x86_64 \
    --probe-out games/fixture/evidence/smoke/run1.json \
    --meta games/fixture/evidence/smoke/run1.meta.json \
    --run-id smoke-r1-... --nonce smoke-...-r1-... \
    --product fixture --play-seconds 60 --warmup-seconds 2 \
    --script-started <script_start_utc>

Exit codes for `run`:
  0  process launched, window found/focused, Space sent, probe final
  2  usage / missing or non-executable artifact
  3  launch or window/focus failure
  4  probe missing, not final, or nonce/run-id mismatch
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import signal
import subprocess
import sys
import time
from datetime import datetime, timezone

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import smoke_window  # noqa: E402


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")


def _read_json(path: str | None) -> dict | None:
    if not path or not os.path.isfile(path):
        return None
    try:
        with open(path, "r", encoding="utf-8") as handle:
            value = json.load(handle)
        return value if isinstance(value, dict) else None
    except (OSError, ValueError):
        return None


def _sha256(path: str | None) -> str | None:
    if not path or not os.path.isfile(path):
        return None
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def _write_json_atomic(path: str, payload: dict) -> None:
    directory = os.path.dirname(path)
    if directory:
        os.makedirs(directory, exist_ok=True)
    temporary = path + ".tmp"
    with open(temporary, "w", encoding="utf-8") as handle:
        json.dump(payload, handle, indent=2, sort_keys=True)
        handle.write("\n")
    os.replace(temporary, path)


def build_player_argv(args) -> list[str]:
    argv = [
        os.path.abspath(args.artifact),
        "-probe-out", os.path.abspath(args.probe_out),
        "-probe-run-id", args.run_id,
        "-probe-nonce", args.nonce,
        "-screen-fullscreen", str(int(args.fullscreen)),
        "-screen-width", str(int(args.screen_width)),
        "-screen-height", str(int(args.screen_height)),
        "-logFile", os.path.abspath(args.log),
    ]
    # The acceptance run must start from real input, never probe autostart.
    if any("probe-autostart" in item for item in argv):
        raise SystemExit("smoke_launch: refusing to build an autostart command")
    return argv


def build_env(display_name: str) -> dict:
    env = dict(os.environ)
    for key in ("RUN_PROBE_OUT", "RUN_PROBE_RUN_ID", "RUN_PROBE_NONCE", "RUN_PROBE_AUTOSTART"):
        env.pop(key, None)
    env["DISPLAY"] = display_name
    return env


def _kill_process(proc: subprocess.Popen, timeout: float = 10.0) -> dict:
    result = {"terminated": False, "killed": False, "returncode": proc.poll()}
    if proc.poll() is not None:
        return result
    try:
        proc.terminate()
        result["terminated"] = True
    except Exception:
        pass
    try:
        proc.wait(timeout=timeout)
    except subprocess.TimeoutExpired:
        try:
            proc.kill()
            result["killed"] = True
        except Exception:
            pass
        try:
            proc.wait(timeout=5.0)
        except subprocess.TimeoutExpired:
            pass
    result["returncode"] = proc.poll()
    return result


def _parse_utc(value: str | None) -> datetime | None:
    if not value:
        return None
    try:
        return datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return None


def cmd_run(args) -> int:
    artifact = os.path.abspath(args.artifact)
    probe_out = os.path.abspath(args.probe_out)
    meta_path = os.path.abspath(args.meta)
    log_path = os.path.abspath(args.log)
    display_name = args.display_name or os.environ.get("DISPLAY") or ":0"

    meta = {
        "schema": 1,
        "kind": "smoke_run",
        "run": int(args.run_index),
        "artifact": artifact,
        "probe_out": probe_out,
        "meta": meta_path,
        "log": log_path,
        "run_id": args.run_id,
        "nonce": args.nonce,
        "script_started_utc": args.script_started,
        "display": display_name,
        "autostart": False,
        "input_method": "xtest-space",
        "play_seconds_requested": float(args.play_seconds),
        "warmup_seconds": float(args.warmup_seconds),
        "window_timeout_seconds": float(args.window_timeout),
        "dry_run": bool(args.dry_run),
        "errors": [],
        "ok": False,
    }

    errors = meta["errors"]
    if not args.run_id:
        errors.append("empty run-id")
    if not args.nonce:
        errors.append("empty nonce")
    if not args.run_id or not args.nonce:
        print("smoke_launch: refusing to launch without a fresh non-empty run-id and nonce", file=sys.stderr)
        _write_json_atomic(meta_path, meta)
        return 2
    if not os.path.isfile(artifact):
        print(f"smoke_launch: artifact not found: {artifact}", file=sys.stderr)
        meta["errors"].append(f"artifact not found: {artifact}")
        _write_json_atomic(meta_path, meta)
        return 2
    if not os.access(artifact, os.X_OK):
        print(f"smoke_launch: artifact is not executable: {artifact}", file=sys.stderr)
        meta["errors"].append(f"artifact not executable: {artifact}")
        _write_json_atomic(meta_path, meta)
        return 2

    argv = build_player_argv(args)
    meta["argv"] = argv
    meta["env_keys"] = {"DISPLAY": display_name, "RUN_PROBE_AUTOSTART": "absent"}
    if any("probe-autostart" in item for item in argv):
        meta["autostart"] = True
        errors.append("autostart flag present; rejecting")

    if args.dry_run:
        meta["ok"] = not errors
        _write_json_atomic(meta_path, meta)
        print(json.dumps({"dry_run": True, "argv": argv, "meta": meta_path}, indent=2))
        return 0 if meta["ok"] else 2

    env = build_env(display_name)
    if "RUN_PROBE_AUTOSTART" in env:
        errors.append("RUN_PROBE_AUTOSTART leaked into the player environment")

    proc: subprocess.Popen | None = None
    window: dict | None = None
    input_sent = False
    play_timer_start: float | None = None
    exit_code = 0
    stage = "launch"

    try:
        os.makedirs(os.path.dirname(log_path) or ".", exist_ok=True)
        os.makedirs(os.path.dirname(probe_out) or ".", exist_ok=True)
        log_handle = open(log_path, "wb")
        meta["launch_utc"] = utc_now()
        proc = subprocess.Popen(
            argv,
            stdin=subprocess.DEVNULL,
            stdout=log_handle,
            stderr=subprocess.STDOUT,
            env=env,
            start_new_session=True,
            close_fds=True,
        )
        log_handle.close()
        meta["pid"] = proc.pid
        stage = "window"
        window = smoke_window.find_window(
            pid=proc.pid,
            title=args.product,
            timeout=float(args.window_timeout),
            display_name=display_name,
        )
        meta["window_utc"] = utc_now()
        meta["window"] = window
        window_pid = window.get("pid")
        if window_pid not in (None, proc.pid):
            raise smoke_window.WindowError(
                f"matched window pid {window_pid} does not belong to the launched player pid {proc.pid}; "
                "refusing to send input"
            )

        if float(args.warmup_seconds) > 0:
            time.sleep(float(args.warmup_seconds))
        if proc.poll() is not None:
            errors.append(f"player exited before input (exit {proc.returncode})")
        else:
            # RunProbe writes 1 Hz in a player; its first write proves the scene is live
            # and the splash is over before Space is injected.
            probe_ready_deadline = time.monotonic() + 30.0
            probe_ready = None
            while time.monotonic() < probe_ready_deadline:
                probe_ready = _read_json(probe_out)
                if probe_ready is not None or proc.poll() is not None:
                    break
                time.sleep(0.1)
            meta["probe_ready_before_input"] = probe_ready is not None
            if probe_ready is None:
                errors.append("RunProbe did not write before input (scene not ready)")
            else:
                stage = "input"
                park = smoke_window.park_pointer(
                    x=args.park_x, y=args.park_y, display_name=display_name
                )
                pointer = park.get("after")
                meta["pointer"] = pointer
                if pointer != {"x": 4, "y": 4}:
                    errors.append(f"pointer is not parked exactly at (4,4): {pointer!r}")
                focus = smoke_window.focus_window(window["id"], display_name=display_name)
                meta["focus_ok"] = bool(focus.get("focus_ok"))
                meta["focus"] = focus
                if not meta["focus_ok"]:
                    errors.append("player window did not take input focus; Space not sent")
                else:
                    key = smoke_window.send_space(window["id"], display_name=display_name)
                    meta["input_sent_utc"] = key.get("input_sent_utc")
                    meta["input_completed_utc"] = key.get("input_completed_utc")
                    meta["input_keycode"] = key.get("keycode")
                    input_sent = bool(key.get("sent"))
                    if not input_sent:
                        errors.append("Space was not sent")
        play_timer_start = time.monotonic()

        # Always wait the full play window, even when start input did not land.
        wait_seconds = max(0.0, float(args.play_seconds)) + max(0.0, float(args.grace_seconds))
        deadline = time.monotonic() + wait_seconds
        while time.monotonic() < deadline:
            if proc.poll() is not None:
                break
            time.sleep(0.25)

        stage = "close"
        meta["close_requested_utc"] = utc_now()
        close_sent = False
        if proc.poll() is None:
            try:
                close_sent = bool(
                    smoke_window.close_window(window["id"], display_name=display_name).get("sent")
                )
            except smoke_window.WindowError as exc:
                errors.append(f"WM_DELETE close failed: {exc}")
            meta["close_method"] = "wm-delete" if close_sent else "sigterm"
            if close_sent:
                deadline = time.monotonic() + float(args.close_timeout)
                next_resend = time.monotonic() + 5.0
                resends = 0
                while time.monotonic() < deadline and proc.poll() is None:
                    if time.monotonic() >= next_resend and resends < 1:
                        try:
                            smoke_window.close_window(window["id"], display_name=display_name)
                            resends += 1
                            meta["close_resend_utc"] = utc_now()
                        except smoke_window.WindowError:
                            pass
                        next_resend = time.monotonic() + 5.0
                    time.sleep(0.25)
                meta["close_resends"] = resends
                if proc.poll() is None:
                    errors.append("player did not exit after WM_DELETE; escalating")
            kill = _kill_process(proc, timeout=10.0)
            if kill["terminated"] or kill["killed"]:
                meta["kill_fallback"] = kill
        meta["exit_utc"] = utc_now()
        meta["exit_code"] = proc.poll()
        if proc.poll() is None:
            errors.append("player process still alive after kill escalation")
    except smoke_window.WindowError as exc:
        errors.append(f"{stage}: {exc}")
        exit_code = 3
    except Exception as exc:  # noqa: BLE001 - evidence must record every failure
        errors.append(f"{stage}: {type(exc).__name__}: {exc}")
        exit_code = 3
    finally:
        if proc is not None and proc.poll() is None:
            kill = _kill_process(proc, timeout=10.0)
            meta["kill_fallback"] = kill
        meta["input_sent"] = input_sent
        if play_timer_start is not None:
            meta["play_window_seconds_elapsed"] = round(time.monotonic() - play_timer_start, 3)

        stage = "probe"
        probe = None
        probe_deadline = time.monotonic() + 5.0
        while time.monotonic() < probe_deadline:
            probe = _read_json(probe_out)
            if probe is not None and probe.get("final") is True:
                break
            time.sleep(0.1)
        if probe is None:
            errors.append(f"probe file missing or unreadable: {probe_out}")
            exit_code = exit_code or 4
        else:
            meta["probe_exists"] = True
            meta["probe_final"] = bool(probe.get("final"))
            meta["probe_sha256"] = _sha256(probe_out)
            meta["probe_nonce"] = probe.get("nonce")
            meta["probe_run_id"] = probe.get("run_id")
            meta["probe_state"] = probe.get("state")
            meta["probe_play_entries"] = probe.get("play_entries")
            if not meta["probe_final"]:
                errors.append("probe is not final (unclean shutdown)")
                exit_code = exit_code or 4
            if probe.get("nonce") != args.nonce:
                errors.append("probe nonce does not match the fresh run nonce")
                exit_code = exit_code or 4
            if probe.get("run_id") != args.run_id:
                errors.append("probe run_id does not match the launched run_id")
                exit_code = exit_code or 4

        meta["ok"] = not errors and bool(meta.get("probe_final"))
        _write_json_atomic(meta_path, meta)

    if exit_code == 0 and not meta.get("ok"):
        exit_code = 4 if meta.get("probe_exists") else 3
    return exit_code


def cmd_wait_window(args) -> int:
    try:
        window = smoke_window.find_window(
            pid=args.pid,
            title=args.title,
            timeout=float(args.timeout),
            display_name=args.display_name,
        )
    except smoke_window.WindowError as exc:
        print(json.dumps({"ok": False, "error": str(exc)}, indent=2))
        return 3
    print(json.dumps({"ok": True, "window": window}, indent=2, sort_keys=True))
    return 0


def cmd_kill(args) -> int:
    result = {"pid": args.pid, "ok": False, "terminated": False, "killed": False}
    try:
        os.kill(args.pid, signal.SIGTERM)
        result["terminated"] = True
    except ProcessLookupError:
        result["ok"] = True
        print(json.dumps(result, indent=2))
        return 0
    except Exception as exc:  # noqa: BLE001
        result["error"] = str(exc)
        print(json.dumps(result, indent=2))
        return 3
    deadline = time.monotonic() + float(args.timeout)
    alive = True
    while time.monotonic() < deadline:
        try:
            os.kill(args.pid, 0)
        except ProcessLookupError:
            alive = False
            break
        time.sleep(0.2)
    if alive:
        try:
            os.kill(args.pid, signal.SIGKILL)
            result["killed"] = True
        except Exception as exc:  # noqa: BLE001
            result["error"] = str(exc)
    result["ok"] = not alive or result["killed"]
    print(json.dumps(result, indent=2))
    return 0 if result["ok"] else 3


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--display-name", default=None)
    sub = parser.add_subparsers(dest="command", required=True)

    run_parser = sub.add_parser("run", help="launch one full smoke run")
    run_parser.add_argument("--artifact", required=True)
    run_parser.add_argument("--probe-out", required=True)
    run_parser.add_argument("--meta", required=True)
    run_parser.add_argument("--log", required=True)
    run_parser.add_argument("--run-id", required=True)
    run_parser.add_argument("--nonce", required=True)
    run_parser.add_argument("--product", required=True)
    run_parser.add_argument("--run-index", type=int, default=1)
    run_parser.add_argument("--play-seconds", type=float, default=60.0)
    run_parser.add_argument("--grace-seconds", type=float, default=3.0)
    run_parser.add_argument("--warmup-seconds", type=float, default=2.0)
    run_parser.add_argument("--window-timeout", type=float, default=60.0)
    run_parser.add_argument("--close-timeout", type=float, default=20.0)
    run_parser.add_argument("--screen-width", type=int, default=1920)
    run_parser.add_argument("--screen-height", type=int, default=1080)
    run_parser.add_argument("--fullscreen", type=int, choices=(0, 1), default=1)
    run_parser.add_argument("--park-x", type=int, default=4)
    run_parser.add_argument("--park-y", type=int, default=4)
    run_parser.add_argument("--script-started", default=None)
    run_parser.add_argument("--dry-run", action="store_true")

    wait_parser = sub.add_parser("wait-window", help="wait for a player window")
    wait_parser.add_argument("--pid", type=int, required=True)
    wait_parser.add_argument("--title", default=None)
    wait_parser.add_argument("--timeout", type=float, default=60.0)

    kill_parser = sub.add_parser("kill", help="terminate a player process")
    kill_parser.add_argument("--pid", type=int, required=True)
    kill_parser.add_argument("--timeout", type=float, default=10.0)

    args = parser.parse_args(argv)
    if args.command == "run":
        return cmd_run(args)
    if args.command == "wait-window":
        return cmd_wait_window(args)
    if args.command == "kill":
        return cmd_kill(args)
    return 2


if __name__ == "__main__":
    sys.exit(main())
