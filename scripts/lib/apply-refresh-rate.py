#!/usr/bin/env python3
"""Dynamic built-in display refresh rate setter for GNOME Wayland (Mutter)."""

from __future__ import annotations

import os
import sys
import time
from pathlib import Path
from gi.repository import Gio, GLib  # type: ignore

MUTTER_NAME = "org.gnome.Mutter.DisplayConfig"
MUTTER_PATH = "/org/gnome/Mutter/DisplayConfig"
UPOWER_NAME = "org.freedesktop.UPower"
UPOWER_PATH = "/org/freedesktop/UPower"
CONF_PATH = Path(__file__).resolve().parent.parent / "tweaks.conf"


def load_config() -> dict[str, str]:
    cfg: dict[str, str] = {}
    if not CONF_PATH.is_file():
        return cfg
    for raw in CONF_PATH.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        cfg[k.strip()] = v.strip().strip('"').strip("'")
    return cfg


def is_on_battery() -> bool:
    try:
        sys_bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
        res = sys_bus.call_sync(
            UPOWER_NAME,
            UPOWER_PATH,
            "org.freedesktop.DBus.Properties",
            "Get",
            GLib.Variant("(ss)", (UPOWER_NAME, "OnBattery")),
            GLib.VariantType("(v)"),
            Gio.DBusCallFlags.NONE,
            2000,
            None,
        )
        return bool(res.unpack()[0])
    except Exception:
        # Sysfs fallback covers barrel AC and USB-C PD supplies
        ps_dir = Path("/sys/class/power_supply")
        if ps_dir.is_dir():
            for online_file in ps_dir.glob("*/online"):
                try:
                    if online_file.read_text(encoding="utf-8").strip() == "1":
                        return False
                except OSError:
                    continue
        return False


def pick_mode(modes: list, target_hz: float, vrr_pref: str):
    current = next((m for m in modes if "is-current" in m[6]), None)
    base = current or next((m for m in modes if "is-preferred" in m[6]), None) or modes[0]
    w, h = base[1], base[2]

    same_res = [m for m in modes if m[1] == w and m[2] == h]
    if not same_res:
        same_res = modes

    if vrr_pref == "on":
        want_vrr = True
    elif vrr_pref == "off":
        want_vrr = False
    else:
        want_vrr = base[6].get("refresh-rate-mode") == "variable"

    vrr_filtered = [
        m for m in same_res if (m[6].get("refresh-rate-mode") == "variable") == want_vrr
    ]
    pool = vrr_filtered or same_res
    best = min(pool, key=lambda m: (abs(float(m[3]) - target_hz), 0 if m[0] == base[0] else 1))
    return current, best


def get_mutter_proxy() -> Gio.DBusProxy:
    return Gio.DBusProxy.new_for_bus_sync(
        Gio.BusType.SESSION,
        Gio.DBusProxyFlags.NONE,
        None,
        MUTTER_NAME,
        MUTTER_PATH,
        MUTTER_NAME,
        None,
    )


def apply_refresh(target_hz: float, vrr_pref: str) -> int:
    proxy = None
    state = None
    # Wait briefly at desktop login while Mutter DisplayConfig finishes initializing
    for _ in range(15):
        try:
            proxy = get_mutter_proxy()
            variant = proxy.call_sync(
                "GetCurrentState",
                None,
                Gio.DBusCallFlags.NO_AUTO_START,
                2000,
                None,
            )
            state = variant.unpack()
            if state[1] and state[2]:
                break
        except Exception:
            pass
        time.sleep(0.3)

    if not proxy or not state or not state[1] or not state[2]:
        return 1

    serial, monitors_raw, logical_raw, global_props = state
    monitors_by_conn = {m[0][0]: m for m in monitors_raw}

    target_modes: dict[str, str] = {}
    changed = False

    for m in monitors_raw:
        conn = m[0][0]
        props = m[2]
        if props.get("is-builtin", conn.startswith("eDP-")):
            current, best = pick_mode(m[1], target_hz, vrr_pref)
            target_modes[conn] = best[0]
            if not current or current[0] != best[0]:
                changed = True

    if not target_modes or not changed:
        return 0

    logical_payload = []
    for lm in logical_raw:
        x, y, scale, transform, is_primary, lm_conns, _lm_props = lm
        mon_tuples = []
        for conn, _v, _p, _s in lm_conns:
            m = monitors_by_conn[conn]
            m_modes = m[1]
            m_props = m[2]
            if conn in target_modes:
                mode_id = target_modes[conn]
            else:
                cur = next((x for x in m_modes if "is-current" in x[6]), None)
                pref = next((x for x in m_modes if "is-preferred" in x[6]), None)
                mode_id = (cur or pref or m_modes[0])[0]

            opts = {}
            if "color-mode" in m_props:
                opts["color-mode"] = GLib.Variant("u", int(m_props["color-mode"]))
            if "rgb-range" in m_props:
                opts["rgb-range"] = GLib.Variant("u", int(m_props["rgb-range"]))
            mon_tuples.append((conn, mode_id, opts))

        logical_payload.append((x, y, float(scale), int(transform), bool(is_primary), mon_tuples))

    props_payload = {}
    if global_props.get("supports-changing-layout-mode") and "layout-mode" in global_props:
        props_payload["layout-mode"] = GLib.Variant("u", int(global_props["layout-mode"]))

    lease_list = [
        (m[0][0], m[0][1], m[0][2], m[0][3])
        for m in monitors_raw
        if m[2].get("is-for-lease")
    ]
    if lease_list:
        props_payload["monitors-for-lease"] = GLib.Variant("a(ssss)", lease_list)

    params = GLib.Variant(
        "(uua(iiduba(ssa{sv}))a{sv})",
        (int(serial), 1, logical_payload, props_payload),  # 1 = TEMPORARY (keeps monitors.xml clean)
    )
    proxy.call_sync(
        "ApplyMonitorsConfig",
        params,
        Gio.DBusCallFlags.NO_AUTO_START,
        3000,
        None,
    )
    return 0


def main() -> int:
    cfg = load_config()
    arg = sys.argv[1] if len(sys.argv) > 1 else "auto"
    vrr_pref = cfg.get("REFRESH_VRR", "preserve").lower()

    if arg == "auto":
        if cfg.get("AUTO_REFRESH_ENABLED", "1") != "1":
            return 0
        key = "BATTERY_HZ" if is_on_battery() else "AC_HZ"
        default = "60" if key == "BATTERY_HZ" else "144"
        target_hz = float(cfg.get(key, default))
    elif arg == "battery":
        target_hz = float(cfg.get("BATTERY_HZ", "60"))
    elif arg == "ac":
        target_hz = float(cfg.get("AC_HZ", "144"))
    else:
        target_hz = float(arg)

    return apply_refresh(target_hz, vrr_pref)


if __name__ == "__main__":
    raise SystemExit(main())
