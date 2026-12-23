#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
PREFIX="${HOME}/.local"
LIB="$PREFIX/lib/openpointer-companion"
BIN="$PREFIX/bin"
APPS="$PREFIX/share/applications"
ICONS="$PREFIX/share/icons/hicolor/256x256/apps"

mkdir -p "$LIB" "$BIN" "$APPS" "$ICONS"
rm -rf "$LIB/openpointer" "$LIB/assets"
cp -R "$ROOT/openpointer" "$LIB/openpointer"
cp -R "$ROOT/assets" "$LIB/assets"
cat > "$BIN/openpointer-companion" <<EOF
#!/usr/bin/env bash
set -euo pipefail
export PYTHONPATH="$LIB\${PYTHONPATH:+:\$PYTHONPATH}"
runtime="\${XDG_RUNTIME_DIR:-/run/user/\$(id -u)}"
export XDG_RUNTIME_DIR="\$runtime"
if [[ -z "\${DBUS_SESSION_BUS_ADDRESS:-}" && -S "\$runtime/bus" ]]; then
  export DBUS_SESSION_BUS_ADDRESS="unix:path=\$runtime/bus"
fi
if [[ -z "\${WAYLAND_DISPLAY:-}" && -S "\$runtime/wayland-0" ]]; then
  export WAYLAND_DISPLAY="wayland-0"
fi
if [[ -z "\${DISPLAY:-}" ]]; then
  export DISPLAY=":0"
fi
if [[ -z "\${XAUTHORITY:-}" ]]; then
  if [[ -f "\$HOME/.Xauthority" ]]; then
    export XAUTHORITY="\$HOME/.Xauthority"
  else
    auth="\$(ls -1 "\$runtime"/.mutter-Xwaylandauth.* 2>/dev/null | tail -n 1 || true)"
    if [[ -n "\$auth" ]]; then
      export XAUTHORITY="\$auth"
    fi
  fi
fi
export GDK_BACKEND="\${GDK_BACKEND:-x11}"
exec python3 -m openpointer "\$@"
EOF
chmod 755 "$BIN/openpointer-companion"
install -m 644 "$ROOT/assets/icon-light.png" "$ICONS/openpointer-companion.png"
install -m 644 "$ROOT/openpointer-companion.desktop" "$APPS/openpointer-companion.desktop"
sed -i "s|^Exec=.*|Exec=$BIN/openpointer-companion|" "$APPS/openpointer-companion.desktop"
sed -i "s|^Icon=.*|Icon=$ICONS/openpointer-companion.png|" "$APPS/openpointer-companion.desktop"
echo "Installed OpenPointer Companion to $BIN/openpointer-companion"
