#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
CONF_FILE="$SCRIPT_DIR/tweaks.conf"
APPLY_REFRESH_PY="$SCRIPT_DIR/lib/apply-refresh-rate.py"
STEAM_WRAPPER="$HOME/.local/bin/nvidia-steam-wrapper/steam"
ENV_FILE="$HOME/.config/environment.d/10-gaming-nvidia.conf"
MANGOHUD_CONF="$HOME/.config/MangoHud/MangoHud.conf"
STEAM_IGPU_DESKTOP="$HOME/.local/share/applications/steam-igpu.desktop"
USER_SVC_FILE="$HOME/.config/systemd/user/auto-refresh-rate.service"
BOOT_ENTRY="/boot/loader/entries/2026-08-07_14-33-28_linux.conf"
BOOT_BACKUP_DIR="/root/boot-opt-backup"

if [[ -r "$CONF_FILE" ]]; then
  # shellcheck source=/dev/null
  source "$CONF_FILE"
fi

usage() {
  cat <<EOF
Usage: $(basename "$0") <command> [args]

Commands:
  status                    Tampilkan status semua tweaks & daya saat ini
  refresh [auto|battery|ac|Hz]
                            Set refresh rate layar internal sekarang
  fps <0|limit>             Set/hapus fps_limit di MangoHud (0 = off)
  steam-igpu [args...]      Buka Steam lewat Intel iGPU (RTX 4050 tetap tidur)
  apply <section|all>       Terapkan ulang / customisasi config dari tweaks.conf
  undo <section|all>        Kembalikan tweak tertentu atau semua ke default

Sections for apply / undo:
  refresh       Auto refresh rate user service (AC/Battery)
  steam         Steam NVIDIA/iGPU wrapper, env, MangoHud, Btrfs +C, Nvidia PM
  sysctl        vm.max_map_count, split_lock_mitigate, TCP BBR+fq
  zram          zram-generator swap
  journal       Batas ukuran log systemd-journald
  wifi-storage  Wi-Fi regdom, fstrim.timer, /boot noauto,x-systemd.automount
  boot          mkinitcpio (systemd/lz4/no-kms) & systemd-boot silent/BGRT
  all           Semua section di atas
EOF
}

write_user_service() {
  mkdir -p "$(dirname "$USER_SVC_FILE")"
  cat <<EOF > "$USER_SVC_FILE"
[Unit]
Description=Dynamic Auto Refresh Rate (AC/Battery)
After=graphical-session.target
Requisite=graphical-session.target
PartOf=graphical-session.target

[Service]
Type=simple
ExecStart=$SCRIPT_DIR/lib/auto-refresh-daemon.sh
Restart=on-failure
RestartSec=2

[Install]
WantedBy=graphical-session.target
EOF
}

write_steam_wrapper_and_desktop() {
  mkdir -p "$(dirname "$STEAM_WRAPPER")" "$(dirname "$ENV_FILE")" "$(dirname "$STEAM_IGPU_DESKTOP")"
  cat <<EOF > "$ENV_FILE"
SLSM_STEAM_BIN=$STEAM_WRAPPER
DXVK_FILTER_DEVICE_NAME=${DXVK_FILTER:-NVIDIA}
VKD3D_FILTER_DEVICE_NAME=${VKD3D_FILTER:-NVIDIA}
EOF

  cat <<'EOF' > "$STEAM_WRAPPER"
#!/bin/sh
CONF_FILE="$HOME/Scripts/tweaks.conf"
STEAM_ON_AC="nvidia"
STEAM_ON_BATTERY="nvidia"
NVIDIA_VK_DEVICE="10de:28a1"

if [ -r "$CONF_FILE" ]; then
  . "$CONF_FILE"
fi

if [ "${STEAM_FORCE_IGPU:-0}" = "1" ]; then
  mode="igpu"
else
  on_ac=0
  for f in /sys/class/power_supply/*/online; do
    if [ -r "$f" ] && [ "$(cat "$f" 2>/dev/null)" = "1" ]; then
      on_ac=1
      break
    fi
  done
  if [ "$on_ac" = "1" ]; then
    mode="${STEAM_ON_AC:-nvidia}"
  else
    mode="${STEAM_ON_BATTERY:-nvidia}"
  fi
fi

if [ "$mode" = "igpu" ]; then
  unset __NV_PRIME_RENDER_OFFLOAD __VK_LAYER_NV_optimus __GLX_VENDOR_LIBRARY_NAME MESA_VK_DEVICE_SELECT DRI_PRIME
  export DXVK_FILTER_DEVICE_NAME="${DXVK_FILTER:-NVIDIA}"
  export VKD3D_FILTER_DEVICE_NAME="${VKD3D_FILTER:-NVIDIA}"
else
  export __NV_PRIME_RENDER_OFFLOAD=1
  export __VK_LAYER_NV_optimus=NVIDIA_only
  export __GLX_VENDOR_LIBRARY_NAME=nvidia
  export MESA_VK_DEVICE_SELECT="${NVIDIA_VK_DEVICE:-10de:28a1}"
fi

exec /usr/lib/steam/steam "$@"
EOF
  chmod +x "$STEAM_WRAPPER"

  cat <<EOF > "$STEAM_IGPU_DESKTOP"
[Desktop Entry]
Name=Steam (Battery / iGPU)
Comment=Launch Steam on Intel iGPU so RTX 4050 stays suspended while downloading/browsing
Exec=$SCRIPT_DIR/steam-igpu %U
Icon=steam
Terminal=false
Type=Application
Categories=Network;FileTransfer;Game;
PrefersNonDefaultGPU=false
X-KDE-RunOnDiscreteGpu=false
EOF
  command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$HOME/.local/share/applications" >/dev/null 2>&1 || true
}

apply_mangohud_fps() {
  local limit="${1:-${MANGOHUD_FPS_LIMIT:-0}}"
  mkdir -p "$(dirname "$MANGOHUD_CONF")"
  if [[ ! -f "$MANGOHUD_CONF" ]]; then
    for tok in ${MANGOHUD_BASE_LINES:-gpu_power cpu_power vram ram}; do
      echo "$tok" >> "$MANGOHUD_CONF"
    done
  fi
  python3 - "$MANGOHUD_CONF" "$limit" <<'PYEOF'
import sys
from pathlib import Path
p = Path(sys.argv[1])
limit = int(sys.argv[2])
lines = [l for l in p.read_text(encoding="utf-8").splitlines() if not l.strip().startswith("fps_limit=")]
if limit > 0:
    lines.append(f"fps_limit={limit}")
p.write_text("\n".join(lines) + "\n", encoding="utf-8")
PYEOF
}

update_conf_key() {
  local key="$1" val="$2"
  python3 - "$CONF_FILE" "$key" "$val" <<'PYEOF'
import sys
from pathlib import Path
p = Path(sys.argv[1])
k, v = sys.argv[2], sys.argv[3]
lines = p.read_text(encoding="utf-8").splitlines()
out = []
done = False
for l in lines:
    if l.startswith(f"{k}="):
        out.append(f"{k}={v}")
        done = True
    else:
        out.append(l)
if not done:
    out.append(f"{k}={v}")
p.write_text("\n".join(out) + "\n", encoding="utf-8")
PYEOF
}

apply_refresh_section() {
  if [[ "${AUTO_REFRESH_ENABLED:-1}" == "1" ]]; then
    write_user_service
    systemctl --user daemon-reload
    systemctl --user enable --now auto-refresh-rate.service
    python3 "$APPLY_REFRESH_PY" auto
  else
    systemctl --user disable --now auto-refresh-rate.service 2>/dev/null || true
    python3 "$APPLY_REFRESH_PY" "${AC_HZ:-144}"
  fi
}

undo_refresh_section() {
  systemctl --user disable --now auto-refresh-rate.service 2>/dev/null || true
  rm -f "$USER_SVC_FILE"
  systemctl --user daemon-reload
  python3 "$APPLY_REFRESH_PY" "${AC_HZ:-144}" || true
}

apply_steam_user_parts() {
  write_steam_wrapper_and_desktop
  apply_mangohud_fps "${MANGOHUD_FPS_LIMIT:-0}"
  systemctl --user import-environment SLSM_STEAM_BIN DXVK_FILTER_DEVICE_NAME VKD3D_FILTER_DEVICE_NAME 2>/dev/null || true
  for d in "$HOME/.local/share/Steam/steamapps/compatdata" "$HOME/.local/share/Steam/steamapps/shadercache"; do
    [[ -d "$d" ]] && chattr +C "$d" 2>/dev/null || true
  done
  local vdf="$HOME/.local/share/Steam/config/config.vdf"
  if [[ -f "$vdf" ]]; then
    python3 - "$vdf" <<'PYEOF'
import re, sys
from pathlib import Path
p = Path(sys.argv[1])
txt = p.read_text(encoding="utf-8", errors="ignore")
new = re.sub(r'("DisableShaderCache"\s+)"1"', r'\g<1>"0"', txt)
if new != txt:
    p.write_text(new, encoding="utf-8")
PYEOF
  fi
}

undo_steam_user_parts() {
  rm -f "$ENV_FILE" "$STEAM_WRAPPER" "$STEAM_IGPU_DESKTOP"
  rmdir "$HOME/.local/bin/nvidia-steam-wrapper" 2>/dev/null || true
  command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$HOME/.local/share/applications" >/dev/null 2>&1 || true
  systemctl --user unset-environment SLSM_STEAM_BIN DXVK_FILTER_DEVICE_NAME VKD3D_FILTER_DEVICE_NAME 2>/dev/null || true
  apply_mangohud_fps 0
  for d in "$HOME/.local/share/Steam/steamapps/compatdata" "$HOME/.local/share/Steam/steamapps/shadercache"; do
    [[ -d "$d" ]] && chattr -C "$d" 2>/dev/null || true
  done
}

build_root_apply_snippet() {
  local sec="$1"
  case "$sec" in
    steam)
      cat <<'ROOTEOF'
cat <<'EOF' > /etc/udev/rules.d/80-nvidia-pm.rules
ACTION=="add", SUBSYSTEM=="pci", ATTR{vendor}=="0x10de", ATTR{class}=="0x03[0-9]*", ATTR{power/control}="auto"
EOF
udevadm control --reload-rules
udevadm trigger -s pci -a vendor=0x10de || true
systemctl enable --now switcheroo-control.service
ROOTEOF
      ;;
    sysctl)
      cat <<ROOTEOF
printf 'vm.max_map_count = %s\n' '${VM_MAX_MAP_COUNT:-2147483642}' > /etc/sysctl.d/99-game-max-map.conf
printf 'kernel.split_lock_mitigate = %s\n' '${SPLIT_LOCK_MITIGATE:-0}' > /etc/sysctl.d/99-splitlock.conf
cat > /etc/sysctl.d/99-tcp-bbr.conf <<'CONF'
net.core.default_qdisc = ${TCP_QDISC:-fq}
net.ipv4.tcp_congestion_control = ${TCP_CONGESTION:-bbr}
net.core.rmem_max = ${NET_RMEM_MAX:-16777216}
net.core.wmem_max = ${NET_WMEM_MAX:-16777216}
net.ipv4.tcp_wmem = ${TCP_WMEM:-4096 65536 16777216}
net.ipv4.tcp_mtu_probing = ${TCP_MTU_PROBING:-1}
CONF
sysctl --system >/dev/null
ROOTEOF
      ;;
    zram)
      cat <<ROOTEOF
printf '[zram0]\nzram-size = %s\ncompression-algorithm = %s\n' '${ZRAM_SIZE:-ram}' '${ZRAM_ALGO:-zstd}' > /etc/systemd/zram-generator.conf
systemctl daemon-reload
systemctl restart systemd-zram-setup@zram0.service
ROOTEOF
      ;;
    journal)
      cat <<ROOTEOF
mkdir -p /etc/systemd/journald.conf.d
printf '[Journal]\nSystemMaxUse=%s\nRuntimeMaxUse=%s\n' '${JOURNAL_SYSTEM_MAX:-200M}' '${JOURNAL_RUNTIME_MAX:-100M}' > /etc/systemd/journald.conf.d/00-journal-size.conf
systemctl restart systemd-journald
ROOTEOF
      ;;
    wifi-storage)
      cat <<ROOTEOF
if [[ -f /etc/conf.d/wireless-regdom ]]; then
  python3 - '${WIFI_REGDOM:-ID}' <<'PYEOF'
import sys
from pathlib import Path
reg = sys.argv[1]
p = Path('/etc/conf.d/wireless-regdom')
lines = p.read_text().splitlines()
out = []
done = False
for l in lines:
    if l.lstrip('#').startswith('WIRELESS_REGDOM='):
        if not done:
            out.append(f'WIRELESS_REGDOM="{reg}"')
            done = True
    else:
        out.append(l)
if not done:
    out.append(f'WIRELESS_REGDOM="{reg}"')
p.write_text('\n'.join(out) + '\n')
PYEOF
fi
iw reg set '${WIFI_REGDOM:-ID}' || true
if [[ '${FSTRIM_TIMER_ENABLED:-1}' == '1' ]]; then
  systemctl enable --now fstrim.timer
else
  systemctl disable --now fstrim.timer || true
fi
python3 - <<'PYEOF'
from pathlib import Path
p = Path('/etc/fstab')
lines = p.read_text().splitlines()
out = []
changed = False
for l in lines:
    s = l.strip()
    if s and not s.startswith('#'):
        cols = l.split()
        if len(cols) >= 4 and cols[1] == '/boot':
            opts = cols[3].split(',')
            for flag in ('noauto', 'x-systemd.automount'):
                if flag not in opts:
                    opts.append(flag)
                    changed = True
            cols[3] = ','.join(opts)
            l = '\t'.join(cols)
    out.append(l)
if changed:
    p.write_text('\n'.join(out) + '\n')
PYEOF
systemctl daemon-reload
if [[ '${WIFI_DYNAMIC_POWERSAVE:-1}' == '1' ]]; then
  cat > /usr/local/bin/wifi-powersave-sync <<'WIFIEOF'
#!/usr/bin/env bash
set -euo pipefail
on_ac=0
for f in /sys/class/power_supply/*/online; do
  [[ -r "\$f" ]] || continue
  if [[ "\$(<"\$f")" == "1" ]]; then
    on_ac=1
    break
  fi
done
mode="on"
[[ "\$on_ac" == "1" ]] && mode="off"
for w in /sys/class/net/*/wireless; do
  [[ -e "\$w" ]] || continue
  iface="\$(basename "\$(dirname "\$w")")"
  iw dev "\$iface" set power_save "\$mode" 2>/dev/null || true
done
WIFIEOF
  chmod 755 /usr/local/bin/wifi-powersave-sync
  printf 'SUBSYSTEM=="power_supply", ACTION=="change", RUN+="/usr/local/bin/wifi-powersave-sync"\n' > /etc/udev/rules.d/81-wifi-powersave.rules
  cat > /etc/NetworkManager/dispatcher.d/10-wifi-powersave <<'DISPEOF'
#!/usr/bin/env bash
case "\${2:-}" in
  up|connectivity-change)
    /usr/local/bin/wifi-powersave-sync || true
    ;;
esac
DISPEOF
  chmod 755 /etc/NetworkManager/dispatcher.d/10-wifi-powersave
  udevadm control --reload-rules
  /usr/local/bin/wifi-powersave-sync || true
else
  rm -f /etc/udev/rules.d/81-wifi-powersave.rules /etc/NetworkManager/dispatcher.d/10-wifi-powersave /usr/local/bin/wifi-powersave-sync
  udevadm control --reload-rules
  for w in /sys/class/net/*/wireless; do
    [[ -e "\$w" ]] || continue
    iw dev "\$(basename "\$(dirname "\$w")")" set power_save on 2>/dev/null || true
  done
fi
if [[ '${DNS_CACHE_ENABLED:-1}' == '1' ]]; then
  mkdir -p /etc/systemd/resolved.conf.d
  cat > /etc/systemd/resolved.conf.d/10-dns-cache.conf <<'DNSEOF'
[Resolve]
Cache=yes
DNSStubListener=yes
FallbackDNS=1.1.1.1 8.8.8.8
DNSEOF
  if [[ -f /etc/resolv.conf && ! -L /etc/resolv.conf && ! -e /etc/resolv.conf.pre-tweakctl ]]; then
    cp -a /etc/resolv.conf /etc/resolv.conf.pre-tweakctl
  fi
  systemctl enable --now systemd-resolved
  ln -sf /run/systemd/resolve/stub-resolv.conf /etc/resolv.conf
  systemctl reload NetworkManager 2>/dev/null || systemctl restart NetworkManager 2>/dev/null || true
else
  rm -f /etc/systemd/resolved.conf.d/10-dns-cache.conf
  systemctl disable --now systemd-resolved || true
  if [[ -L /etc/resolv.conf ]]; then
    rm -f /etc/resolv.conf
  fi
  systemctl restart NetworkManager 2>/dev/null || true
fi
ROOTEOF
      ;;
    boot)
      cat <<ROOTEOF
mkdir -p '$BOOT_BACKUP_DIR'
[[ -e '$BOOT_BACKUP_DIR/mkinitcpio.conf.bak' ]] || cp -a /etc/mkinitcpio.conf '$BOOT_BACKUP_DIR/mkinitcpio.conf.bak'
[[ -e '$BOOT_BACKUP_DIR/loader.conf.bak' ]] || cp -a /boot/loader/loader.conf '$BOOT_BACKUP_DIR/loader.conf.bak'
[[ -e '$BOOT_BACKUP_DIR/2026-08-07_14-33-28_linux.conf.bak' ]] || cp -a '$BOOT_ENTRY' '$BOOT_BACKUP_DIR/2026-08-07_14-33-28_linux.conf.bak'

rc=0
python3 - '${MKINITCPIO_MODULES:-i915}' '${MKINITCPIO_HOOKS:-base systemd autodetect microcode modconf keyboard sd-vconsole block filesystems}' '${MKINITCPIO_COMPRESSION:-lz4}' '${MKINITCPIO_COMPRESSION_OPTIONS:--9}' <<'PYEOF' || rc=\$?
import sys
from pathlib import Path
mods, hooks, comp, comp_opts = sys.argv[1:5]
p = Path('/etc/mkinitcpio.conf')
txt = p.read_text()
lines = txt.splitlines()
out = []
want_mod = f'MODULES=({mods})'
want_hooks = f'HOOKS=({hooks})'
want_comp = f'COMPRESSION="{comp}"'
want_opts = f'COMPRESSION_OPTIONS=({comp_opts})'
for l in lines:
    s = l.strip()
    if s.startswith('MODULES=('):
        out.append(want_mod)
    elif s.startswith('HOOKS=('):
        out.append(want_hooks)
    elif s in ('#COMPRESSION="lz4"', 'COMPRESSION="lz4"'):
        out.append(want_comp if comp == 'lz4' else '#COMPRESSION="lz4"')
    elif s in ('#COMPRESSION="zstd"', 'COMPRESSION="zstd"'):
        out.append(want_comp if comp == 'zstd' else '#COMPRESSION="zstd"')
    elif s == '#COMPRESSION_OPTIONS=()' or s.startswith('COMPRESSION_OPTIONS=('):
        out.append(want_opts)
    else:
        out.append(l)
new_txt = '\n'.join(out) + '\n'
if new_txt != txt:
    p.write_text(new_txt)
    sys.exit(10)
PYEOF
need_initrd=0
if [[ "\$rc" -eq 10 ]]; then
  need_initrd=1
elif [[ "\$rc" -ne 0 ]]; then
  exit "\$rc"
fi

printf 'timeout 0\nconsole-mode %s\n' '${BOOT_CONSOLE_MODE:-keep}' > /boot/loader/loader.conf
python3 - '$BOOT_ENTRY' '${BOOT_SILENT_PARAMS:-quiet loglevel=3 systemd.show_status=auto rd.udev.log_level=3 vt.global_cursor_default=0}' <<'PYEOF'
import sys
from pathlib import Path
entry, silent = sys.argv[1:3]
p = Path(entry)
lines = p.read_text().splitlines()
out = []
base_opts = f'options root=PARTUUID=bc8d1ea1-dae0-44ea-871e-796f63f64e33 zswap.enabled=0 rootflags=subvol=@ rw rootfstype=btrfs {silent}'
for l in lines:
    if l.startswith('options '):
        out.append(base_opts)
    else:
        out.append(l)
p.write_text('\n'.join(out) + '\n')
PYEOF

if pacman -Q plymouth >/dev/null 2>&1; then
  pacman -Rns --noconfirm plymouth
  need_initrd=1
fi
if (( need_initrd )); then
  mkinitcpio -P
fi
ROOTEOF
      ;;
  esac
}

build_root_undo_snippet() {
  local sec="$1"
  case "$sec" in
    steam)
      cat <<'ROOTEOF'
rm -f /etc/udev/rules.d/80-nvidia-pm.rules
udevadm control --reload-rules
systemctl disable --now switcheroo-control.service || true
ROOTEOF
      ;;
    sysctl)
      cat <<'ROOTEOF'
rm -f /etc/sysctl.d/99-game-max-map.conf /etc/sysctl.d/99-splitlock.conf /etc/sysctl.d/99-tcp-bbr.conf
sysctl -w vm.max_map_count=65530 >/dev/null || true
sysctl -w kernel.split_lock_mitigate=1 >/dev/null || true
sysctl -w net.core.default_qdisc=fq_codel >/dev/null || true
sysctl -w net.ipv4.tcp_congestion_control=cubic >/dev/null || true
sysctl -w net.core.rmem_max=4194304 >/dev/null || true
sysctl -w net.core.wmem_max=4194304 >/dev/null || true
sysctl -w net.ipv4.tcp_wmem="4096 16384 4194304" >/dev/null || true
sysctl -w net.ipv4.tcp_mtu_probing=0 >/dev/null || true
sysctl --system >/dev/null
ROOTEOF
      ;;
    zram)
      cat <<'ROOTEOF'
swapoff /dev/zram0 2>/dev/null || true
systemctl stop systemd-zram-setup@zram0.service 2>/dev/null || true
rm -f /etc/systemd/zram-generator.conf
systemctl daemon-reload
ROOTEOF
      ;;
    journal)
      cat <<'ROOTEOF'
rm -f /etc/systemd/journald.conf.d/00-journal-size.conf
systemctl restart systemd-journald
ROOTEOF
      ;;
    wifi-storage)
      cat <<'ROOTEOF'
if [[ -f /etc/conf.d/wireless-regdom ]]; then
  sed -i 's/^WIRELESS_REGDOM=/#WIRELESS_REGDOM=/' /etc/conf.d/wireless-regdom
fi
iw reg set 00 || true
systemctl disable --now fstrim.timer || true
python3 - <<'PYEOF'
from pathlib import Path
p = Path('/etc/fstab')
lines = p.read_text().splitlines()
out = []
for l in lines:
    s = l.strip()
    if s and not s.startswith('#'):
        cols = l.split()
        if len(cols) >= 4 and cols[1] == '/boot':
            opts = [o for o in cols[3].split(',') if o not in ('noauto', 'x-systemd.automount')]
            cols[3] = ','.join(opts)
            l = '\t'.join(cols)
    out.append(l)
p.write_text('\n'.join(out) + '\n')
PYEOF
systemctl daemon-reload
rm -f /etc/udev/rules.d/81-wifi-powersave.rules /etc/NetworkManager/dispatcher.d/10-wifi-powersave /usr/local/bin/wifi-powersave-sync
udevadm control --reload-rules
for w in /sys/class/net/*/wireless; do
  [[ -e "$w" ]] || continue
  iw dev "$(basename "$(dirname "$w")")" set power_save on 2>/dev/null || true
done
rm -f /etc/systemd/resolved.conf.d/10-dns-cache.conf
systemctl disable --now systemd-resolved || true
if [[ -L /etc/resolv.conf ]]; then
  rm -f /etc/resolv.conf
fi
systemctl restart NetworkManager 2>/dev/null || true
ROOTEOF
      ;;
    boot)
      cat <<ROOTEOF
if [[ -f '$BOOT_BACKUP_DIR/mkinitcpio.conf.bak' ]]; then
  cp -a '$BOOT_BACKUP_DIR/mkinitcpio.conf.bak' /etc/mkinitcpio.conf
fi
if [[ -f '$BOOT_BACKUP_DIR/loader.conf.bak' ]]; then
  cp -a '$BOOT_BACKUP_DIR/loader.conf.bak' /boot/loader/loader.conf
fi
if [[ -f '$BOOT_BACKUP_DIR/2026-08-07_14-33-28_linux.conf.bak' ]]; then
  cp -a '$BOOT_BACKUP_DIR/2026-08-07_14-33-28_linux.conf.bak' '$BOOT_ENTRY'
fi
pacman -S --needed --noconfirm plymouth
mkinitcpio -P
ROOTEOF
      ;;
  esac
}

run_root_batch() {
  local payload="$1"
  [[ -n "$payload" ]] || return 0
  pkexec bash -c "set -euo pipefail"$'\n'"$payload"
}

show_status() {
  local power_uw ac_online on_batt gpu_pm svc_state hz_cur zram_line reg_country
  power_uw="$(cat /sys/class/power_supply/BAT0/power_now 2>/dev/null || echo 0)"
  ac_online=0
  for f in /sys/class/power_supply/*/online; do
    [[ -r "$f" && "$(cat "$f" 2>/dev/null)" == "1" ]] && ac_online=1
  done
  on_batt=$([[ "$ac_online" == "1" ]] && echo "AC (Plugged)" || echo "Battery")
  gpu_pm="$(cat /sys/bus/pci/devices/0000:01:00.0/power/runtime_status 2>/dev/null || echo unknown)"
  svc_state="$(systemctl --user is-active auto-refresh-rate.service 2>/dev/null || true)/$(systemctl --user is-enabled auto-refresh-rate.service 2>/dev/null || true)"
  hz_cur="$(python3 - <<'PYEOF' 2>/dev/null || echo unknown
from gi.repository import Gio
p = Gio.DBusProxy.new_for_bus_sync(Gio.BusType.SESSION, Gio.DBusProxyFlags.NONE, None, "org.gnome.Mutter.DisplayConfig", "/org/gnome/Mutter/DisplayConfig", "org.gnome.Mutter.DisplayConfig", None)
s = p.call_sync("GetCurrentState", None, Gio.DBusCallFlags.NO_AUTO_START, 1500, None).unpack()
for m in s[1]:
    if m[2].get("is-builtin", m[0][0].startswith("eDP-")):
        cur = next((x for x in m[1] if "is-current" in x[6]), None)
        if cur:
            print(f"{m[0][0]} {cur[0]}")
PYEOF
)"

  echo "=== Power & GPU ==="
  awk -v uw="$power_uw" -v st="$on_batt" 'BEGIN {printf "Sumber: %s | Daya laptop: %.2f W\n", st, uw/1000000}'
  echo "RTX 4050 runtime PM: $gpu_pm (rule: $(test -f /etc/udev/rules.d/80-nvidia-pm.rules && echo on || echo off))"
  echo "switcheroo-control: $(systemctl is-active switcheroo-control.service 2>/dev/null || true) / $(systemctl is-enabled switcheroo-control.service 2>/dev/null || true)"
  echo "Steam wrapper: $(test -x "$STEAM_WRAPPER" && echo active || echo missing) (AC=${STEAM_ON_AC:-nvidia}, Batt=${STEAM_ON_BATTERY:-nvidia})"
  echo "MangoHud config: $(tr '\n' ' ' < "$MANGOHUD_CONF" 2>/dev/null || echo none)"

  echo "=== Auto Refresh Rate ==="
  echo "Service: $svc_state | Panel: $hz_cur | Config: Battery=${BATTERY_HZ:-60}Hz AC=${AC_HZ:-144}Hz VRR=${REFRESH_VRR:-preserve}"
  pgrep -fa "[a]uto-refresh-daemon|[d]bus-monitor.*UPower" | awk '{print "PID " $1 ": " $2 " " $3}' || true

  echo "=== Sysctl ==="
  sysctl -n vm.max_map_count kernel.split_lock_mitigate net.core.default_qdisc net.ipv4.tcp_congestion_control net.core.rmem_max net.core.wmem_max net.ipv4.tcp_mtu_probing | awk '{a[NR]=$0} END{printf "max_map=%s | split_lock=%s | qdisc=%s | cc=%s | rmem=%s | wmem=%s | mtu_probe=%s\n", a[1], a[2], a[3], a[4], a[5], a[6], a[7]}'

  echo "=== ZRAM & Journal & Storage ==="
  zram_line="$(zramctl --noheadings 2>/dev/null || echo none)"
  echo "ZRAM: $zram_line"
  echo "Journald conf: $(test -f /etc/systemd/journald.conf.d/00-journal-size.conf && tr '\n' ' ' < /etc/systemd/journald.conf.d/00-journal-size.conf || echo default)"
  reg_country="$(iw reg get 2>/dev/null | awk '/^country/{print $2; exit}')"
  wifi_ps="$(iw dev wlan0 get power_save 2>/dev/null | awk '{print $3}')"
  echo "Wi-Fi regdom: ${reg_country:-unknown} | power_save: ${wifi_ps:-unknown} | systemd-resolved: $(systemctl is-active systemd-resolved 2>/dev/null || echo inactive) | fstrim.timer: $(systemctl is-enabled fstrim.timer 2>/dev/null || echo disabled)"

  echo "=== Boot & Plymouth ==="
  echo "plymouth pkg: $(pacman -Q plymouth 2>/dev/null || echo removed)"
  grep -E "^(MODULES|HOOKS|COMPRESSION)" /etc/mkinitcpio.conf
  systemd-analyze | head -n 2
}

cmd="${1:-status}"
shift || true

case "$cmd" in
  status)
    show_status
    ;;
  refresh)
    python3 "$APPLY_REFRESH_PY" "${1:-auto}"
    ;;
  fps)
    [[ $# -eq 1 ]] || { echo "Usage: $0 fps <0|limit>" >&2; exit 1; }
    update_conf_key "MANGOHUD_FPS_LIMIT" "$1"
    apply_mangohud_fps "$1"
    echo "MangoHud fps_limit set to $1"
    ;;
  steam-igpu)
    exec "$SCRIPT_DIR/steam-igpu" "$@"
    ;;
  apply)
    if [[ $# -eq 0 || "${1:-}" == "all" ]]; then
      apply_refresh_section
      apply_steam_user_parts
      payload=""
      for s in steam sysctl zram journal wifi-storage boot; do
        payload+="$(build_root_apply_snippet "$s")"$'\n'
      done
      run_root_batch "$payload"
    else
      payload=""
      for sec in "$@"; do
        case "$sec" in
          refresh)
            apply_refresh_section
            ;;
          steam)
            apply_steam_user_parts
            payload+="$(build_root_apply_snippet steam)"$'\n'
            ;;
          sysctl|zram|journal|wifi-storage|boot)
            payload+="$(build_root_apply_snippet "$sec")"$'\n'
            ;;
          *)
            usage; exit 1 ;;
        esac
      done
      if [[ -n "$payload" ]]; then
        run_root_batch "$payload"
      fi
    fi
    ;;
  undo)
    sec="${1:-}"
    [[ -n "$sec" ]] || { usage; exit 1; }
    case "$sec" in
      refresh)
        undo_refresh_section
        ;;
      steam)
        undo_steam_user_parts
        run_root_batch "$(build_root_undo_snippet steam)"
        ;;
      sysctl|zram|journal|wifi-storage|boot)
        run_root_batch "$(build_root_undo_snippet "$sec")"
        ;;
      all)
        undo_refresh_section
        undo_steam_user_parts
        payload=""
        for s in steam sysctl zram journal wifi-storage boot; do
          payload+="$(build_root_undo_snippet "$s")"$'\n'
        done
        run_root_batch "$payload"
        ;;
      *)
        usage; exit 1 ;;
    esac
    ;;
  -h|--help|help)
    usage
    ;;
  *)
    usage
    exit 1
    ;;
esac
