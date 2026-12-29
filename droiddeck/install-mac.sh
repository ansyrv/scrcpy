#!/usr/bin/env zsh
set -euo pipefail

DIR="${0:A:h}"
BIN_DIR="${DIR}/scrcpy-bin"
APP_PATH="/Applications/DroidDeck Scrcpy.app"
OLD_APP_PATH="/Applications/DroidDeck.app"

ARCH="$(uname -m)"
if [[ "$ARCH" == "arm64" ]]; then
  ASSET_ARCH="aarch64"
else
  ASSET_ARCH="x86_64"
fi

if [[ ! -x "${BIN_DIR}/scrcpy" ]]; then
  echo "Скачиваю актуальный scrcpy для macOS (${ASSET_ARCH})..."
  URL="$(curl -sL https://api.github.com/repos/Genymobile/scrcpy/releases/latest \
    | grep -E '"browser_download_url"' \
    | grep "macos-${ASSET_ARCH}" \
    | head -n1 \
    | cut -d'"' -f4)"
  if [[ -z "$URL" ]]; then
    echo "Не удалось найти релиз для macOS (${ASSET_ARCH})."
    exit 1
  fi
  mkdir -p "$BIN_DIR"
  curl -L -o /tmp/scrcpy-macos.tar.gz "$URL"
  tar -xzf /tmp/scrcpy-macos.tar.gz -C "$BIN_DIR" --strip-components=1
  rm -f /tmp/scrcpy-macos.tar.gz
fi

chmod +x "${DIR}/DroidDeck.command"

echo "Создаю ${APP_PATH}..."
osacompile -o "$APP_PATH" -e "do shell script \"open '${DIR}/DroidDeck.command'\""
rm -f "${APP_PATH}/Contents/Resources/Assets.car"
defaults delete "${APP_PATH}/Contents/Info" CFBundleIconName 2>/dev/null || true

if [[ -f "${DIR}/icon.png" ]] && command -v swift >/dev/null 2>&1; then
  swift -e "
  import AppKit
  if let img = NSImage(contentsOfFile: \"${DIR}/icon.png\") {
    NSWorkspace.shared.setIcon(img, forFile: \"${APP_PATH}\", options: [])
  }
  "
fi

rm -rf "$OLD_APP_PATH"
codesign --force --deep --sign - "$APP_PATH" >/dev/null 2>&1 || true

if ! defaults read com.apple.dock persistent-apps | grep -q "DroidDeck%20Scrcpy.app"; then
  defaults write com.apple.dock persistent-apps -array-add "<dict><key>tile-data</key><dict><key>file-data</key><dict><key>_CFURLString</key><string>file:///Applications/DroidDeck%20Scrcpy.app/</string><key>_CFURLStringType</key><integer>15</integer></dict><key>file-label</key><string>DroidDeck Scrcpy</string></dict></dict>"
fi

killall Dock 2>/dev/null || true
echo "Готово! DroidDeck Scrcpy.app установлен и добавлен в Dock."
