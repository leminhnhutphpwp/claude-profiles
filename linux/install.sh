#!/usr/bin/env bash
# Install Claude Profiles for the current user: command, menu entry, Desktop icon.
# Re-run after adding a profile or changing a nickname so the right-click actions follow.
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
BIN="$HOME/.local/bin/claude-profiles"
APPS="$HOME/.local/share/applications"
ENTRY="$APPS/claude-profiles.desktop"

python3 -c 'import gi; gi.require_version("Gtk", "3.0"); from gi.repository import Gtk' 2>/dev/null || {
  echo "Thiếu PyGObject/GTK 3. Cài bằng: sudo apt install python3-gi gir1.2-gtk-3.0" >&2
  exit 1
}

mkdir -p "$(dirname "$BIN")" "$APPS"
ln -sfn "$DIR/claude-profiles" "$BIN"
for size in 48 64 128 256; do
  dest="$HOME/.local/share/icons/hicolor/${size}x${size}/apps"
  mkdir -p "$dest"
  cp "$DIR/icons/claude-profiles-$size.png" "$dest/claude-profiles.png"
done

python3 - "$BIN" "$ENTRY" "$DIR" <<'PY'
import os
import sys

bin_path, entry, here = sys.argv[1:4]
sys.path.insert(0, here)
from claude_profiles import core  # noqa: E402

profiles = core.discover()
nicks = core.nicknames()
lines = [
    "[Desktop Entry]",
    "Type=Application",
    "Version=1.0",
    "Name=Claude Profiles",
    "Comment=Mở nhanh các profile Claude Desktop và nhập lại phiên còn thiếu",
    f"Exec={bin_path}",
    "Icon=claude-profiles",
    "Terminal=false",
    "Categories=Utility;Development;",
    "StartupWMClass=claude-profiles",
    "Actions=" + "".join(f"open-{p.id};" for p in profiles),
]
for p in profiles:
    name = f"Mở {p.label}" + (f" ({nicks[p.id]})" if p.id in nicks else "")
    if p.is_main:
        command = "env -u XDG_CONFIG_HOME -u CLAUDE_CONFIG_DIR claude-desktop"
    else:
        command = f"env XDG_CONFIG_HOME={p.xdg} CLAUDE_CONFIG_DIR={p.config_dir} claude-desktop"
    lines += ["", f"[Desktop Action open-{p.id}]", f"Name={name}", f"Exec={command}"]
with open(entry, "w") as handle:
    handle.write("\n".join(lines) + "\n")
os.chmod(entry, 0o755)
PY

desktop_dir="$(xdg-user-dir DESKTOP 2>/dev/null || echo "$HOME/Desktop")"
if [[ -d "$desktop_dir" ]]; then
  cp "$ENTRY" "$desktop_dir/claude-profiles.desktop"
  chmod +x "$desktop_dir/claude-profiles.desktop"
  gio set "$desktop_dir/claude-profiles.desktop" metadata::trusted true 2>/dev/null || true
fi
update-desktop-database "$APPS" 2>/dev/null || true
gtk-update-icon-cache -q "$HOME/.local/share/icons/hicolor" 2>/dev/null || true
echo "Đã cài: $BIN, $ENTRY và icon trên Desktop."
