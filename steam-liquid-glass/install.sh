#!/usr/bin/env bash
# Installs Liquid Glass for Steam as a systemd user service that keeps the theme injected.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
UNIT_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
UNIT="$UNIT_DIR/steam-liquid-glass.service"

# Fails early (and creates the debug flag file) if no Steam install is found.
python3 "$DIR/injector.py" --check

mkdir -p "$UNIT_DIR"
cat >"$UNIT" <<EOF
[Unit]
Description=Liquid Glass theme for the Steam client
After=graphical-session.target

[Service]
ExecStart=/usr/bin/env python3 $DIR/injector.py
Restart=always
RestartSec=5

[Install]
WantedBy=default.target
EOF

systemctl --user daemon-reload
systemctl --user enable --now steam-liquid-glass.service

for d in ~/.var/app/com.valvesoftware.Steam/.local/share/Steam ~/.local/share/Steam ~/.steam/steam; do
  if [ -d "$d/steamui" ]; then
    touch "$d/.cef-enable-remote-debugging"
    break
  fi
done

echo "Installed. If Steam was already running before the debug flag existed, restart Steam once."
echo "Logs:   journalctl --user -u steam-liquid-glass -f"
echo "Config: $DIR/theme/config.json (changes apply live)"
