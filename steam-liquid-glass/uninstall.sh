#!/usr/bin/env bash
# Removes the service and strips the theme from the running client.
# Pass --keep-debug to leave Steam's remote-debugging flag in place.
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
UNIT="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/steam-liquid-glass.service"

systemctl --user disable --now steam-liquid-glass.service 2>/dev/null
rm -f "$UNIT"
systemctl --user daemon-reload
python3 "$DIR/injector.py" --remove 2>/dev/null || true

if [ "${1:-}" != "--keep-debug" ]; then
  for d in ~/.var/app/com.valvesoftware.Steam/.local/share/Steam ~/.local/share/Steam ~/.steam/steam; do
    rm -f "$d/.cef-enable-remote-debugging"
  done
  echo "Removed the CEF debug flag; it stops applying after Steam's next restart."
fi
rm -rf "${XDG_CACHE_HOME:-$HOME/.cache}/steam-liquid-glass"
echo "Uninstalled."
