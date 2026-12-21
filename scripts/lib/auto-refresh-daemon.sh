#!/usr/bin/env bash
set -u

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
CONF_FILE="$SCRIPT_DIR/tweaks.conf"
APPLY_PY="$SCRIPT_DIR/lib/apply-refresh-rate.py"

apply_now() {
  local enabled="1"
  if [[ -r "$CONF_FILE" ]]; then
    # shellcheck source=/dev/null
    source "$CONF_FILE"
    enabled="${AUTO_REFRESH_ENABLED:-1}"
  fi
  [[ "$enabled" == "1" ]] || return 0
  python3 "$APPLY_PY" auto >/dev/null 2>&1 || true
}

# Sync immediately at desktop session start
apply_now

# Event-driven D-Bus watch (0% CPU idle, no polling)
in_sleep=0
while IFS= read -r line <&3; do
  case "$line" in
    *"member=PrepareForSleep"*)
      in_sleep=1
      ;;
    *"OnBattery"*)
      in_sleep=0
      apply_now
      ;;
    *"boolean false"*)
      if (( in_sleep )); then
        in_sleep=0
        apply_now
      fi
      ;;
    *"signal "*)
      in_sleep=0
      ;;
  esac
done 3< <(
  exec stdbuf -oL dbus-monitor --system \
    "type='signal',sender='org.freedesktop.UPower',path='/org/freedesktop/UPower',interface='org.freedesktop.DBus.Properties',member='PropertiesChanged'" \
    "type='signal',sender='org.freedesktop.login1',path='/org/freedesktop/login1',interface='org.freedesktop.login1.Manager',member='PrepareForSleep'" \
    2>/dev/null
)

exit 1
