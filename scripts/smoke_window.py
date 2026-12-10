#!/usr/bin/env python3
"""Locate/park/focus the standalone player window and send XTEST keys.

This is Agent C's self-contained X11 helper; it does not import or call B's
scripts/window_ctl.py. It is used by scripts/smoke_launch.py, but every
subcommand also works on its own for evidence gathering.

Read-only commands: status, find, info, and every --dry-run form.
Write commands: park (warps the pointer), focus (EWMH activate + input focus),
send-space (XTEST press/release), close (WM_DELETE_WINDOW).

Exit codes:
  0  success
  2  usage error
  3  X11/display/window failure
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import time
from datetime import datetime, timezone


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")


class WindowError(RuntimeError):
    """X11 or window lookup failure."""


def _xlib():
    try:
        from Xlib import X, XK, display, protocol  # noqa: F401
        from Xlib.ext import xtest  # noqa: F401
    except Exception as exc:  # pragma: no cover - environment error
        raise WindowError(f"python-xlib is required: {exc}") from exc
    return X, XK, display, protocol, xtest


def open_display(name: str | None = None):
    _, _, xdisplay, _, _ = _xlib()
    display_name = name or os.environ.get("DISPLAY") or ":0"
    try:
        return xdisplay.Display(display_name)
    except Exception as exc:
        raise WindowError(f"cannot open X display {display_name!r}: {exc}") from exc


def _atom(display, name: str) -> int:
    return display.intern_atom(name)


def _property(window, atom: int, property_type=None, sizehint: int = 1024):
    X, _, _, _, _ = _xlib()
    try:
        return window.get_full_property(
            atom, X.AnyPropertyType if property_type is None else property_type,
            sizehint=sizehint,
        )
    except Exception:
        return None


def _window_pid(display, window) -> int | None:
    prop = _property(window, _atom(display, "_NET_WM_PID"))
    if prop is None or len(prop.value) == 0:
        return None
    try:
        return int(prop.value[0])
    except (TypeError, ValueError):
        return None


def _window_name(display, window) -> str:
    prop = _property(window, _atom(display, "_NET_WM_NAME"), _atom(display, "UTF8_STRING"))
    if prop is not None and len(prop.value):
        try:
            return bytes(prop.value).decode("utf-8", "replace")
        except Exception:
            pass
    try:
        name = window.get_wm_name()
        if name:
            return str(name)
    except Exception:
        pass
    return ""


def _window_class(window) -> str:
    try:
        klass = window.get_wm_class()
        if klass:
            return ".".join(str(part) for part in klass)
    except Exception:
        pass
    return ""


def _is_viewable(window) -> bool:
    X, _, _, _, _ = _xlib()
    try:
        return window.get_attributes().map_state == X.IsViewable
    except Exception:
        return False


def _root_geometry(display, window) -> dict:
    try:
        geo = window.get_geometry()
        translated = window.translate_coords(display.screen().root, 0, 0)
        x, y = int(translated.x), int(translated.y)
        width, height = int(geo.width), int(geo.height)
    except Exception:
        x = y = width = height = 0
    return {"x": x, "y": y, "width": width, "height": height, "area": width * height}


def _candidate(display, window) -> dict:
    return {
        "id": int(window.id),
        "id_hex": hex(int(window.id)),
        "pid": _window_pid(display, window),
        "title": _window_name(display, window),
        "class": _window_class(window),
        "geometry": _root_geometry(display, window),
        "viewable": _is_viewable(window),
    }


def _safe_window(display, window_id: int):
    try:
        return display.create_resource_object("window", int(window_id))
    except Exception as exc:
        raise WindowError(f"cannot create window resource for {window_id}: {exc}") from exc


def _walk_tree(window, ids: list[int], depth: int, max_depth: int) -> None:
    if depth > max_depth:
        return
    try:
        tree = window.query_tree()
    except Exception:
        return
    for child in tree.children:
        try:
            ids.append(int(child.id))
        except Exception:
            continue
        _walk_tree(child, ids, depth + 1, max_depth)


def collect_windows(display, max_depth: int = 2) -> list[dict]:
    X, _, _, _, _ = _xlib()
    root = display.screen().root
    ids: list[int] = []
    prop = _property(root, _atom(display, "_NET_CLIENT_LIST"), sizehint=4096)
    if prop is not None:
        for value in prop.value:
            try:
                ids.append(int(value))
            except (TypeError, ValueError):
                continue
    extra: list[int] = []
    _walk_tree(root, extra, 0, max_depth)
    for window_id in extra:
        if window_id not in ids:
            ids.append(window_id)

    candidates = []
    seen: set[int] = set()
    for window_id in ids:
        if window_id in seen:
            continue
        seen.add(window_id)
        try:
            window = _safe_window(display, window_id)
            if not _is_viewable(window):
                continue
            candidate = _candidate(display, window)
            if candidate["geometry"]["width"] <= 1 or candidate["geometry"]["height"] <= 1:
                continue
            candidates.append(candidate)
        except Exception:
            continue
    return candidates


def find_window(
    pid: int | None = None,
    title: str | None = None,
    timeout: float = 30.0,
    display_name: str | None = None,
) -> dict:
    """Poll until a matching viewable window appears; return its metadata."""
    display = open_display(display_name)
    deadline = time.monotonic() + max(0.0, timeout)
    candidates: list[dict] = []
    try:
        while True:
            candidates = collect_windows(display)
            if pid is not None:
                matches = [item for item in candidates if item["pid"] == pid]
                if not matches and title:
                    # A player normally sets _NET_WM_PID. Only fall back to windows
                    # whose PID is unknown; never inject into another app/Editor that
                    # merely shares the product title.
                    needle = title.lower()
                    matches = [
                        item
                        for item in candidates
                        if item["pid"] is None
                        and (
                            needle in (item["title"] or "").lower()
                            or needle in (item["class"] or "").lower()
                        )
                    ]
            elif title:
                needle = title.lower()
                matches = [
                    item
                    for item in candidates
                    if needle in (item["title"] or "").lower()
                    or needle in (item["class"] or "").lower()
                ]
            else:
                matches = []
            if matches:
                # Prefer exact pid matches, then the largest viewable window.
                if pid is not None:
                    exact = [item for item in matches if item["pid"] == pid]
                    if exact:
                        return max(exact, key=lambda item: item["geometry"]["area"])
                return max(matches, key=lambda item: item["geometry"]["area"])
            if time.monotonic() >= deadline:
                break
            time.sleep(0.2)
    finally:
        display.close()
    raise WindowError(
        f"no window found for pid={pid!r} title={title!r} within {timeout:.1f}s "
        f"(saw {len(candidates)} viewable windows)"
    )


def current_pointer(display) -> dict:
    pointer = display.screen().root.query_pointer()
    return {"x": int(pointer.root_x), "y": int(pointer.root_y)}


def park_pointer(x: int = 4, y: int = 4, display_name: str | None = None, dry_run: bool = False) -> dict:
    display = open_display(display_name)
    try:
        screen = display.screen()
        width, height = int(screen.width_in_pixels), int(screen.height_in_pixels)
        target_x = max(0, min(int(x), width - 1))
        target_y = max(0, min(int(y), height - 1))
        before = current_pointer(display)
        result = {
            "action": "park_pointer",
            "display": display.get_display_name(),
            "screen": {"width": width, "height": height},
            "from": before,
            "to": {"x": target_x, "y": target_y},
            "dry_run": dry_run,
            "moved": False,
        }
        if not dry_run:
            screen.root.warp_pointer(target_x, target_y)
            display.sync()
            result["after"] = current_pointer(display)
            result["moved"] = True
        return result
    finally:
        display.close()


def _is_focus_on(display, target_window, depth_limit: int = 8) -> tuple[bool, int | None]:
    focus = display.get_input_focus().focus
    try:
        focus_id = int(focus.id) if hasattr(focus, "id") else int(focus)
    except Exception:
        focus_id = None
    if focus_id is None or focus_id == 0:
        return False, focus_id
    window = focus
    for _ in range(depth_limit):
        try:
            if int(window.id) == int(target_window.id):
                return True, focus_id
            parent = window.query_tree().parent
            if parent is None:
                break
            window = parent
            if int(window.id) == 0:
                break
        except Exception:
            break
    return False, focus_id


def focus_window(
    window_id: int,
    display_name: str | None = None,
    dry_run: bool = False,
) -> dict:
    X, _, _, protocol, _ = _xlib()
    display = open_display(display_name)
    try:
        window = _safe_window(display, window_id)
        root = display.screen().root
        focus_before, focus_before_id = _is_focus_on(display, window)
        result = {
            "action": "focus_window",
            "window": hex(int(window_id)),
            "focus_before": focus_before,
            "focus_before_window": None if focus_before_id is None else hex(focus_before_id),
            "dry_run": dry_run,
            "focus_ok": focus_before,
        }
        if dry_run:
            return result

        activation = protocol.event.ClientMessage(
            window=window,
            client_type=_atom(display, "_NET_ACTIVE_WINDOW"),
            data=(32, [1, X.CurrentTime, 0, 0, 0]),
        )
        try:
            root.send_event(
                activation,
                event_mask=X.SubstructureRedirectMask | X.SubstructureNotifyMask,
            )
        except Exception:
            pass
        display.flush()

        for _attempt in range(3):
            try:
                window.set_input_focus(X.RevertToParent, X.CurrentTime)
                window.configure(stack_mode=X.Above)
            except Exception:
                pass
            display.sync()
            time.sleep(0.15)
            focus_ok, focus_id = _is_focus_on(display, window)
            if focus_ok:
                break
            time.sleep(0.25)
        else:
            focus_ok = False
            focus_id = _is_focus_on(display, window)[1]

        result["focus_ok"] = bool(focus_ok)
        result["focus_window"] = None if focus_id is None else hex(focus_id)
        return result
    finally:
        display.close()


def _has_xtest(display) -> bool:
    try:
        return bool(display.has_extension("XTEST"))
    except Exception:
        try:
            return any(str(name) == "XTEST" for name in display.list_extensions())
        except Exception:
            return False


def send_space(window_id: int, display_name: str | None = None, dry_run: bool = False) -> dict:
    X, XK, _, _, xtest = _xlib()
    display = open_display(display_name)
    try:
        window = _safe_window(display, window_id)
        focus_ok, focus_id = _is_focus_on(display, window)
        result = {
            "action": "send_space",
            "window": hex(int(window_id)),
            "key": "space",
            "input_method": "xtest-space",
            "focus_ok": bool(focus_ok),
            "focus_window": None if focus_id is None else hex(focus_id),
            "xtest": _has_xtest(display),
            "dry_run": dry_run,
            "sent": False,
        }
        if dry_run:
            result["keycode"] = int(display.keysym_to_keycode(XK.string_to_keysym("space")))
            return result
        if not result["xtest"]:
            raise WindowError("XTEST extension is not available on this display")
        if not focus_ok:
            raise WindowError(f"player window {hex(int(window_id))} does not have input focus; refusing to send Space")
        keycode = int(display.keysym_to_keycode(XK.string_to_keysym("space")))
        if keycode <= 0:
            raise WindowError("space keysym did not resolve to a keycode")
        result["keycode"] = keycode
        result["input_sent_utc"] = utc_now()
        xtest.fake_input(display, X.KeyPress, keycode)
        display.sync()
        time.sleep(0.05)
        xtest.fake_input(display, X.KeyRelease, keycode)
        display.sync()
        result["input_completed_utc"] = utc_now()
        result["sent"] = True
        return result
    finally:
        display.close()


def close_window(window_id: int, display_name: str | None = None, dry_run: bool = False) -> dict:
    X, _, _, protocol, _ = _xlib()
    display = open_display(display_name)
    try:
        window = _safe_window(display, window_id)
        wm_protocols = _atom(display, "WM_PROTOCOLS")
        wm_delete = _atom(display, "WM_DELETE_WINDOW")
        supported = False
        prop = _property(window, wm_protocols, sizehint=64)
        if prop is not None:
            supported = any(int(value) == int(wm_delete) for value in prop.value)
        result = {
            "action": "close_window",
            "window": hex(int(window_id)),
            "wm_delete_supported": supported,
            "dry_run": dry_run,
            "sent": False,
        }
        if dry_run or not supported:
            return result
        event = protocol.event.ClientMessage(
            window=window,
            client_type=wm_protocols,
            data=(32, [wm_delete, X.CurrentTime, 0, 0, 0]),
        )
        window.send_event(event)
        display.flush()
        result["sent"] = True
        return result
    finally:
        display.close()


def status(display_name: str | None = None, require_width: int = 0, require_height: int = 0) -> dict:
    display = open_display(display_name)
    try:
        screen = display.screen()
        width, height = int(screen.width_in_pixels), int(screen.height_in_pixels)
        result = {
            "action": "status",
            "ok": True,
            "display": display.get_display_name(),
            "screen": {"width": width, "height": height},
            "pointer": current_pointer(display),
            "xtest": _has_xtest(display),
        }
        if require_width and width < require_width:
            result["ok"] = False
            result["error"] = f"screen width {width} < required {require_width}"
        if require_height and height < require_height:
            result["ok"] = False
            result["error"] = f"screen height {height} < required {require_height}"
        return result
    finally:
        display.close()


def _print(payload: dict, code: int = 0) -> int:
    print(json.dumps(payload, indent=2, sort_keys=True))
    return code


def _parse_window_id(value: str) -> int:
    try:
        return int(value, 0)
    except ValueError as exc:
        raise argparse.ArgumentTypeError(f"invalid window id {value!r}") from exc


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--display-name", default=None, help="X display (default: $DISPLAY or :0)")
    sub = parser.add_subparsers(dest="command", required=True)

    status_parser = sub.add_parser("status", help="print display geometry/pointer/XTEST")
    status_parser.add_argument("--require-width", type=int, default=0)
    status_parser.add_argument("--require-height", type=int, default=0)

    find_parser = sub.add_parser("find", help="locate a viewable player window")
    find_parser.add_argument("--pid", type=int, default=None)
    find_parser.add_argument("--title", default=None)
    find_parser.add_argument("--timeout", type=float, default=30.0)

    info_parser = sub.add_parser("info", help="print one window's metadata")
    info_parser.add_argument("--window", type=_parse_window_id, required=True)

    park_parser = sub.add_parser("park", help="warp the pointer to a safe corner")
    park_parser.add_argument("--x", type=int, default=4)
    park_parser.add_argument("--y", type=int, default=4)
    park_parser.add_argument("--dry-run", action="store_true")

    focus_parser = sub.add_parser("focus", help="activate and focus a window")
    focus_parser.add_argument("--window", type=_parse_window_id, required=True)
    focus_parser.add_argument("--dry-run", action="store_true")

    key_parser = sub.add_parser("send-space", help="send Space with XTEST")
    key_parser.add_argument("--window", type=_parse_window_id, required=True)
    key_parser.add_argument("--dry-run", action="store_true")

    close_parser = sub.add_parser("close", help="send WM_DELETE_WINDOW")
    close_parser.add_argument("--window", type=_parse_window_id, required=True)
    close_parser.add_argument("--dry-run", action="store_true")

    args = parser.parse_args(argv)
    try:
        if args.command == "status":
            result = status(args.display_name, args.require_width, args.require_height)
            return _print(result, 0 if result["ok"] else 3)
        if args.command == "find":
            window = find_window(
                pid=args.pid,
                title=args.title,
                timeout=args.timeout,
                display_name=args.display_name,
            )
            return _print({"action": "find", "window": window})
        if args.command == "info":
            display = open_display(args.display_name)
            try:
                window = _safe_window(display, args.window)
                return _print({"action": "info", "window": _candidate(display, window)})
            finally:
                display.close()
        if args.command == "park":
            return _print(park_pointer(args.x, args.y, args.display_name, args.dry_run))
        if args.command == "focus":
            result = focus_window(args.window, args.display_name, args.dry_run)
            return _print(result, 0 if (args.dry_run or result["focus_ok"]) else 3)
        if args.command == "send-space":
            result = send_space(args.window, args.display_name, args.dry_run)
            return _print(result, 0)
        if args.command == "close":
            return _print(close_window(args.window, args.display_name, args.dry_run))
    except WindowError as exc:
        return _print({"ok": False, "action": args.command, "error": str(exc)}, 3)
    return 2


if __name__ == "__main__":
    sys.exit(main())
