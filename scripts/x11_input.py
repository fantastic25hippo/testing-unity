#!/usr/bin/env python3
"""Send real X11 key events with XTEST.

This is the input half of the native play harness (stalls S6/S12): the Unity CLI
has no input-injection command, so the six state captures are driven by OS-level
keys aimed at one explicit client window id.

Usage:
  x11_input.py tap <key> --window 0x... [--hold-ms 60] [--settle-ms 80]
  x11_input.py hold <key> --window 0x... --ms 500
  x11_input.py sequence --window 0x... --steps "tap:space,wait:250,hold:d:400"

Keys: space, enter, r, w, a, s, d, up, down, left, right (case-insensitive).
Every command prints one JSON object describing the keys sent.  Exit 2 for usage
errors, 3 when XTEST or the key mapping is unavailable.
"""

from __future__ import annotations

import argparse
import json
import sys
import time

try:
    from Xlib import X, XK, display
    from Xlib.ext import xtest
except Exception as exc:  # pragma: no cover - environment guard
    print(f"x11_input: python-xlib unavailable: {exc}", file=sys.stderr)
    raise SystemExit(3)


KEYSYMS = {
    "space": "space",
    "enter": "Return",
    "return": "Return",
    "r": "r",
    "w": "w",
    "a": "a",
    "s": "s",
    "d": "d",
    "up": "Up",
    "down": "Down",
    "left": "Left",
    "right": "Right",
    "escape": "Escape",
    "esc": "Escape",
}


def _display():
    try:
        return display.Display()
    except Exception as exc:
        print(f"x11_input: cannot open DISPLAY: {exc}", file=sys.stderr)
        raise SystemExit(3)


def _keycode(display_, key):
    name = KEYSYMS.get(key.lower())
    if name is None:
        print(f"x11_input: unknown key {key!r}", file=sys.stderr)
        raise SystemExit(2)
    keysym = XK.string_to_keysym(name)
    if not keysym:
        print(f"x11_input: no keysym for {name!r}", file=sys.stderr)
        raise SystemExit(3)
    keycode = display_.keysym_to_keycode(keysym)
    if not keycode:
        print(f"x11_input: no keycode for {name!r}", file=sys.stderr)
        raise SystemExit(3)
    return keycode


def _focused_on(display_, window):
    try:
        focus = display_.get_input_focus().focus
    except Exception:
        return False
    try:
        focus_id = focus.id
    except Exception:
        return False
    if focus_id == window.id:
        return True
    current = focus
    for _ in range(8):
        try:
            parent = current.query_tree().parent
        except Exception:
            return False
        if parent is None:
            return False
        if parent.id == window.id:
            return True
        current = parent
    return False


def _focus(display_, window_id):
    """Ask the window manager to activate the client window and prove focus.

    Sending XTEST keys without checking the target would type into whichever
    window happened to be focused (stall S12).  A stale/invalid window id is a
    hard failure, never a key event to the wrong client.
    """
    root = display_.screen().root
    try:
        window = display_.create_resource_object("window", window_id)
        attributes = window.get_attributes()
    except Exception as exc:
        print(f"x11_input: window 0x{window_id:x} is invalid: {exc}", file=sys.stderr)
        raise SystemExit(3)
    if attributes.map_state != X.IsViewable:
        print(f"x11_input: window 0x{window_id:x} is not viewable", file=sys.stderr)
        raise SystemExit(3)

    atom = display_.intern_atom("_NET_ACTIVE_WINDOW")
    from Xlib import protocol

    event = protocol.event.ClientMessage(
        window=window,
        client_type=atom,
        data=(32, [1, X.CurrentTime, 0, 0, 0]),
    )
    root.send_event(event, event_mask=X.SubstructureRedirectMask | X.SubstructureNotifyMask)
    try:
        window.configure(stack_mode=X.Above)
    except Exception:
        pass
    try:
        window.set_input_focus(X.RevertToParent, X.CurrentTime)
    except Exception:
        pass
    display_.sync()
    for _ in range(10):
        if _focused_on(display_, window):
            return window
        time.sleep(0.1)
    focus = display_.get_input_focus().focus
    try:
        focus_id = hex(focus.id)
    except Exception:
        focus_id = None
    print(
        f"x11_input: refusing to send keys: window 0x{window_id:x} did not take input focus "
        f"(focus={focus_id})",
        file=sys.stderr,
    )
    raise SystemExit(3)


def _press(display_, keycode):
    xtest.fake_input(display_, X.KeyPress, keycode)
    display_.sync()


def _release(display_, keycode):
    xtest.fake_input(display_, X.KeyRelease, keycode)
    display_.sync()


def _tap(display_, keycode, hold_ms, settle_ms):
    _press(display_, keycode)
    time.sleep(max(0, hold_ms) / 1000.0)
    _release(display_, keycode)
    time.sleep(max(0, settle_ms) / 1000.0)


def _describe(display_, window_id, events):
    focus = display_.get_input_focus().focus
    try:
        focus_id = focus.id
    except Exception:
        focus_id = None
    return {
        "ok": True,
        "window": hex(window_id),
        "focus": hex(focus_id) if isinstance(focus_id, int) else focus_id,
        "events": events,
    }


def cmd_tap(args):
    display_ = _display()
    if not display_.has_extension("XTEST"):
        print("x11_input: XTEST extension missing", file=sys.stderr)
        raise SystemExit(3)
    window = _focus(display_, args.window)
    keycode = _keycode(display_, args.key)
    events = [{"key": args.key, "keycode": keycode, "action": "tap", "hold_ms": args.hold_ms}]
    _tap(display_, keycode, args.hold_ms, args.settle_ms)
    print(json.dumps(_describe(display_, window.id, events)))


def cmd_hold(args):
    display_ = _display()
    if not display_.has_extension("XTEST"):
        print("x11_input: XTEST extension missing", file=sys.stderr)
        raise SystemExit(3)
    window = _focus(display_, args.window)
    keycode = _keycode(display_, args.key)
    events = [{"key": args.key, "keycode": keycode, "action": "hold", "hold_ms": args.ms}]
    _press(display_, keycode)
    time.sleep(max(0, args.ms) / 1000.0)
    _release(display_, keycode)
    time.sleep(max(0, args.settle_ms) / 1000.0)
    print(json.dumps(_describe(display_, window.id, events)))


def cmd_sequence(args):
    display_ = _display()
    if not display_.has_extension("XTEST"):
        print("x11_input: XTEST extension missing", file=sys.stderr)
        raise SystemExit(3)
    window = _focus(display_, args.window)
    events = []
    for raw in args.steps.split(","):
        raw = raw.strip()
        if not raw:
            continue
        parts = raw.split(":")
        action = parts[0].lower()
        if action == "wait":
            if len(parts) != 2:
                raise SystemExit(2)
            ms = int(parts[1])
            time.sleep(max(0, ms) / 1000.0)
            events.append({"action": "wait", "ms": ms})
            continue
        if action not in ("tap", "hold"):
            print(f"x11_input: unknown step {raw!r}", file=sys.stderr)
            raise SystemExit(2)
        if len(parts) < 2:
            raise SystemExit(2)
        key = parts[1]
        keycode = _keycode(display_, key)
        if action == "tap":
            hold_ms = int(parts[2]) if len(parts) > 2 else args.hold_ms
            _tap(display_, keycode, hold_ms, args.settle_ms)
            events.append({"action": "tap", "key": key, "keycode": keycode, "hold_ms": hold_ms})
        else:
            if len(parts) < 3:
                raise SystemExit(2)
            hold_ms = int(parts[2])
            _press(display_, keycode)
            time.sleep(max(0, hold_ms) / 1000.0)
            _release(display_, keycode)
            time.sleep(max(0, args.settle_ms) / 1000.0)
            events.append({"action": "hold", "key": key, "keycode": keycode, "hold_ms": hold_ms})
    print(json.dumps(_describe(display_, window.id, events)))


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="command", required=True)

    tap = sub.add_parser("tap", help="press and release one key")
    tap.add_argument("key")
    tap.add_argument("--window", type=lambda value: int(value, 0), required=True)
    tap.add_argument("--hold-ms", type=int, default=60)
    tap.add_argument("--settle-ms", type=int, default=80)
    tap.set_defaults(func=cmd_tap)

    hold = sub.add_parser("hold", help="hold one key for a duration")
    hold.add_argument("key")
    hold.add_argument("--window", type=lambda value: int(value, 0), required=True)
    hold.add_argument("--ms", type=int, default=400)
    hold.add_argument("--settle-ms", type=int, default=80)
    hold.set_defaults(func=cmd_hold)

    sequence = sub.add_parser("sequence", help="run a comma-separated key script")
    sequence.add_argument("--window", type=lambda value: int(value, 0), required=True)
    sequence.add_argument("--steps", required=True, help="tap:space,wait:250,hold:d:400")
    sequence.add_argument("--hold-ms", type=int, default=60)
    sequence.add_argument("--settle-ms", type=int, default=80)
    sequence.set_defaults(func=cmd_sequence)

    args = parser.parse_args(argv)
    try:
        args.func(args)
    except SystemExit:
        raise
    except Exception as exc:
        print(f"x11_input: failed: {exc}", file=sys.stderr)
        raise SystemExit(3)
    return 0


if __name__ == "__main__":
    sys.exit(main())
