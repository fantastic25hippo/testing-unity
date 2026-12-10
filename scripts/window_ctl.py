#!/usr/bin/env python3
"""Locate, resize, focus, park and grab native X11 client windows.

This is the window half of the native capture harness (stalls S3/S6/S10/S12):
acceptance shots are taken from the standalone player's client drawable at its
real 1920x1080 size, never from a scaled Editor Game view.

Subcommands:
  list                       list managed client windows as JSON
  wait --out FILE [...]      wait for a matching client window (pid/title/class)
  geometry --id 0x...        print the client geometry and origin
  resize --id 0x... --width 1920 --height 1080
  focus --id 0x...
  park --x 2400 --y 500      move the pointer away from the player window
  grab --id 0x... --out shot.png [--width 1920 --height 1080]

Exit codes: 0 success, 2 usage/not found, 3 X11 capture failure.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
import time

try:
    from PIL import Image
    from Xlib import X, Xatom, display
    from Xlib.ext import xtest
except Exception as exc:  # pragma: no cover - environment guard
    print(f"window_ctl: dependency unavailable: {exc}", file=sys.stderr)
    raise SystemExit(3)

import numpy as np


def _open():
    try:
        return display.Display()
    except Exception as exc:
        print(f"window_ctl: cannot open DISPLAY: {exc}", file=sys.stderr)
        raise SystemExit(3)


def _client_windows(display_):
    root = display_.screen().root
    prop = root.get_full_property(display_.intern_atom("_NET_CLIENT_LIST"), Xatom.WINDOW)
    ids = list(prop.value) if prop else []
    if not ids:
        # Fallback for window managers without EWMH: walk the tree one level down.
        for child in root.query_tree().children:
            ids.append(child.id)
    return [display_.create_resource_object("window", wid) for wid in ids]


def _name(window, display_):
    net = window.get_full_property(display_.intern_atom("_NET_WM_NAME"), display_.intern_atom("UTF8_STRING"))
    if net and net.value:
        try:
            return bytes(net.value).decode("utf-8", "replace")
        except Exception:
            pass
    try:
        return window.get_wm_name() or ""
    except Exception:
        return ""


def _pid(window, display_):
    prop = window.get_full_property(display_.intern_atom("_NET_WM_PID"), Xatom.CARDINAL)
    if prop and prop.value:
        try:
            return int(prop.value[0])
        except Exception:
            return None
    return None


def _wm_class(window):
    try:
        value = window.get_wm_class()
    except Exception:
        value = None
    if not value:
        return {"instance": "", "class": ""}
    return {"instance": value[0], "class": value[1]}


def _geometry(window, display_):
    geom = window.get_geometry()
    try:
        translated = window.translate_coords(display_.screen().root, 0, 0)
        client_x, client_y = translated.x, translated.y
    except Exception:
        client_x, client_y = geom.x, geom.y
    attributes = window.get_attributes()
    return {
        "x": geom.x,
        "y": geom.y,
        "width": geom.width,
        "height": geom.height,
        "client_x": client_x,
        "client_y": client_y,
        "depth": geom.depth,
        "mapped": attributes.map_state == X.IsViewable,
        "map_state": int(attributes.map_state),
    }


def _describe(window, display_):
    geom = _geometry(window, display_)
    screen = display_.screen()
    return {
        "id": hex(window.id),
        "id_decimal": window.id,
        "title": _name(window, display_),
        "wm_class": _wm_class(window),
        "pid": _pid(window, display_),
        "geometry": geom,
        "screen": {"width": screen.width_in_pixels, "height": screen.height_in_pixels},
    }


def _matches(window, display_, args):
    if args.pid is not None:
        # A pid is authoritative: never fall back to a title/class match that
        # could select a foreign window (stall S12).
        return _pid(window, display_) == args.pid
    title = _name(window, display_)
    if args.title and args.title.lower() in title.lower():
        return True
    if args.klass:
        wm = _wm_class(window)
        if args.klass.lower() in (wm["instance"] + " " + wm["class"]).lower():
            return True
    return False


def _wait_for(display_, args):
    deadline = time.time() + args.timeout
    last_error = None
    while time.time() < deadline:
        for window in _client_windows(display_):
            try:
                if _matches(window, display_, args) and _geometry(window, display_)["mapped"]:
                    return window
            except Exception as exc:
                last_error = str(exc)
                continue
        time.sleep(0.25)
    if last_error:
        print(f"window_ctl: no matching window after {args.timeout}s ({last_error})", file=sys.stderr)
    else:
        print(f"window_ctl: no matching window after {args.timeout}s", file=sys.stderr)
    return None


def _write_json(path, data):
    if not path:
        return
    directory = os.path.dirname(os.path.abspath(path))
    os.makedirs(directory, exist_ok=True)
    with open(path, "w", encoding="utf-8") as handle:
        json.dump(data, handle, indent=2, sort_keys=True)
        handle.write("\n")


def _emit(display_, window, args, human):
    data = _describe(window, display_)
    _write_json(args.out, data)
    if getattr(args, "json", False):
        print(json.dumps(data))
    else:
        print(human)


def cmd_list(args):
    display_ = _open()
    data = {"ok": True, "windows": []}
    for window in _client_windows(display_):
        try:
            if _geometry(window, display_)["mapped"]:
                data["windows"].append(_describe(window, display_))
        except Exception:
            continue
    _write_json(args.out, data)
    print(json.dumps(data, indent=2))


def cmd_wait(args):
    display_ = _open()
    window = _wait_for(display_, args)
    if window is None:
        sys.exit(2)
    _emit(display_, window, args, hex(window.id))


def cmd_geometry(args):
    display_ = _open()
    window = display_.create_resource_object("window", args.id)
    data = _describe(window, display_)
    data["width"] = data["geometry"]["width"]
    data["height"] = data["geometry"]["height"]
    _write_json(args.out, data)
    print(f"{data['geometry']['width']}x{data['geometry']['height']}+{data['geometry']['client_x']}+{data['geometry']['client_y']}")


def cmd_resize(args):
    display_ = _open()
    window = display_.create_resource_object("window", args.id)
    window.configure(width=args.width, height=args.height)
    display_.sync()
    deadline = time.time() + args.timeout
    geom = None
    while time.time() < deadline:
        geom = _geometry(window, display_)
        if geom["width"] == args.width and geom["height"] == args.height:
            data = _describe(window, display_)
            _write_json(args.out, data)
            print(f"{geom['width']}x{geom['height']}")
            return
        time.sleep(0.2)
    print(
        f"window_ctl: resize to {args.width}x{args.height} did not take; "
        f"client is {geom['width']}x{geom['height']}",
        file=sys.stderr,
    )
    sys.exit(2)


def cmd_focus(args):
    display_ = _open()
    window = display_.create_resource_object("window", args.id)
    atom = display_.intern_atom("_NET_ACTIVE_WINDOW")
    from Xlib import protocol

    event = protocol.event.ClientMessage(
        window=window,
        client_type=atom,
        data=(32, [1, X.CurrentTime, 0, 0, 0]),
    )
    display_.screen().root.send_event(
        event, event_mask=X.SubstructureRedirectMask | X.SubstructureNotifyMask
    )
    try:
        window.configure(stack_mode=X.Above)
    except Exception:
        pass
    try:
        window.set_input_focus(X.RevertToParent, X.CurrentTime)
    except Exception:
        pass
    display_.sync()
    focus = display_.get_input_focus().focus
    try:
        focus_id = hex(focus.id)
    except Exception:
        focus_id = None
    data = _describe(window, display_)
    data["input_focus"] = focus_id
    _write_json(args.out, data)
    print(json.dumps({"window": hex(window.id), "input_focus": focus_id}))


def cmd_park(args):
    display_ = _open()
    root = display_.screen().root
    root.warp_pointer(args.x, args.y)
    display_.sync()
    pointer = root.query_pointer()
    data = {
        "ok": True,
        "x": pointer.root_x,
        "y": pointer.root_y,
        "requested_x": args.x,
        "requested_y": args.y,
        "policy": args.policy,
    }
    _write_json(args.out, data)
    print(json.dumps(data))


def cmd_close(args):
    display_ = _open()
    window = display_.create_resource_object("window", args.id)
    atom = display_.intern_atom("WM_DELETE_WINDOW")
    from Xlib import protocol

    event = protocol.event.ClientMessage(window=window, client_type=atom, data=(32, [0, 0, 0, 0, 0]))
    window.send_event(event, event_mask=X.NoEventMask)
    display_.sync()
    data = {"ok": True, "window": hex(window.id), "request": "WM_DELETE_WINDOW"}
    _write_json(args.out, data)
    print(json.dumps(data))


def _decode_image(image, width, height, pixel_order):
    data = image.data
    if len(data) < width * height * 3:
        raise ValueError(f"short image data: {len(data)} bytes for {width}x{height}")
    bpp = len(data) // (width * height)
    if bpp not in (3, 4):
        raise ValueError(f"unsupported bytes-per-pixel {bpp}")
    raw = np.frombuffer(data, dtype=np.uint8).reshape(height, width, bpp)
    if pixel_order == "bgrx":
        rgb = raw[:, :, [2, 1, 0]]
    elif pixel_order == "rgbx":
        rgb = raw[:, :, [0, 1, 2]]
    elif pixel_order == "gray":
        rgb = raw[:, :, 0:1].repeat(3, axis=2)
    else:
        raise ValueError(f"unknown pixel order {pixel_order!r}")
    return np.ascontiguousarray(rgb)


def cmd_grab(args):
    display_ = _open()
    window = display_.create_resource_object("window", args.id)
    geom = _geometry(window, display_)
    if args.width is not None and geom["width"] != args.width:
        print(f"window_ctl: client width {geom['width']} != {args.width}", file=sys.stderr)
        sys.exit(3)
    if args.height is not None and geom["height"] != args.height:
        print(f"window_ctl: client height {geom['height']} != {args.height}", file=sys.stderr)
        sys.exit(3)
    width = args.width or geom["width"]
    height = args.height or geom["height"]
    try:
        result = window.get_image(0, 0, width, height, X.ZPixmap, 0xFFFFFFFF)
        rgb = _decode_image(result, width, height, args.pixel_order)
    except Exception as exc:
        print(f"window_ctl: XGetImage failed: {exc}", file=sys.stderr)
        sys.exit(3)

    image = Image.fromarray(rgb, "RGB")
    directory = os.path.dirname(os.path.abspath(args.out))
    os.makedirs(directory, exist_ok=True)
    image.save(args.out, "PNG")

    raw_bytes = open(args.out, "rb").read()
    luminance = np.asarray(image.convert("L"), dtype=np.float32)
    data = {
        "ok": True,
        "path": os.path.abspath(args.out),
        "window": hex(window.id),
        "width": width,
        "height": height,
        "depth": result.depth,
        "sha256": hashlib.sha256(raw_bytes).hexdigest(),
        "bytes": len(raw_bytes),
        "luminance_stddev": round(float(luminance.std()), 4),
        "uniform": bool(float(luminance.std()) < 0.01),
        "captured_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
    }
    _write_json(args.out_json, data)
    print(json.dumps(data))


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="command", required=True)

    p = sub.add_parser("list", help="list client windows")
    p.add_argument("--out")
    p.set_defaults(func=cmd_list)

    p = sub.add_parser("wait", help="wait for a client window")
    p.add_argument("--pid", type=int)
    p.add_argument("--title", help="case-insensitive substring of the window title")
    p.add_argument("--class", dest="klass", help="case-insensitive substring of WM_CLASS")
    p.add_argument("--timeout", type=float, default=30.0)
    p.add_argument("--out")
    p.add_argument("--json", action="store_true")
    p.set_defaults(func=cmd_wait)

    p = sub.add_parser("geometry", help="print client geometry")
    p.add_argument("--id", type=lambda value: int(value, 0), required=True)
    p.add_argument("--out")
    p.set_defaults(func=cmd_geometry)

    p = sub.add_parser("resize", help="resize a client window")
    p.add_argument("--id", type=lambda value: int(value, 0), required=True)
    p.add_argument("--width", type=int, required=True)
    p.add_argument("--height", type=int, required=True)
    p.add_argument("--timeout", type=float, default=5.0)
    p.add_argument("--out")
    p.set_defaults(func=cmd_resize)

    p = sub.add_parser("focus", help="activate and focus a client window")
    p.add_argument("--id", type=lambda value: int(value, 0), required=True)
    p.add_argument("--out")
    p.set_defaults(func=cmd_focus)

    p = sub.add_parser("park", help="warp the pointer")
    p.add_argument("--x", type=int, required=True)
    p.add_argument("--y", type=int, required=True)
    p.add_argument("--policy", default="explicit")
    p.add_argument("--out")
    p.set_defaults(func=cmd_park)

    p = sub.add_parser("close", help="send WM_DELETE_WINDOW to a client window")
    p.add_argument("--id", type=lambda value: int(value, 0), required=True)
    p.add_argument("--out")
    p.set_defaults(func=cmd_close)

    p = sub.add_parser("grab", help="capture the client drawable as PNG")
    p.add_argument("--id", type=lambda value: int(value, 0), required=True)
    p.add_argument("--out", required=True)
    p.add_argument("--width", type=int)
    p.add_argument("--height", type=int)
    p.add_argument("--pixel-order", choices=["bgrx", "rgbx", "gray"], default="bgrx")
    p.add_argument("--out-json")
    p.set_defaults(func=cmd_grab)

    args = parser.parse_args(argv)
    try:
        args.func(args)
    except SystemExit:
        raise
    except Exception as exc:
        print(f"window_ctl: failed: {exc}", file=sys.stderr)
        raise SystemExit(3)
    return 0


if __name__ == "__main__":
    sys.exit(main())
