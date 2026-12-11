#!/bin/zsh
# Compila MagicDock.app en ./dist (no hace falta Xcode, solo las Command Line Tools).
# Con --instalar, además la copia a /Applications y la abre desde allí.
set -euo pipefail
cd "$(dirname "$0")"

APP="dist/MagicDock.app"
swift build -c release
BIN=".build/release/MagicDock"
if [[ " $* " == *" --universal "* ]]; then
  # Sin Xcode no se puede compilar para los dos procesadores a la vez: se hace
  # una compilación por cada uno y se juntan.
  swift build -c release --triple x86_64-apple-macosx14.0 --scratch-path .build-x86
  swift build -c release --triple arm64-apple-macosx14.0 --scratch-path .build-arm
  mkdir -p .build/universal
  lipo -create .build-arm/release/MagicDock .build-x86/release/MagicDock -output .build/universal/MagicDock
  BIN=".build/universal/MagicDock"
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/MagicDock"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>MagicDock</string>
  <key>CFBundleDisplayName</key><string>MagicDock</string>
  <key>CFBundleIdentifier</key><string>com.pepe.magicdock</string>
  <key>CFBundleExecutable</key><string>MagicDock</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleDevelopmentRegion</key><string>es</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSBluetoothAlwaysUsageDescription</key><string>MagicDock avisa cuando se conectan o desconectan tus auriculares y otros dispositivos Bluetooth.</string>
  <key>NSDownloadsFolderUsageDescription</key><string>MagicDock mira la carpeta Descargas para enseñar el progreso de tus descargas.</string>
  <key>NSDesktopFolderUsageDescription</key><string>MagicDock mira dónde se guardan tus capturas de pantalla para enseñarte la última.</string>
  <key>NSAppleEventsUsageDescription</key><string>MagicDock lee la canción que suena y controla la reproducción en Música y Spotify.</string>
</dict>
</plist>
PLIST

# Los textos con los que macOS pide los permisos, en los tres idiomas (siguen el idioma del Mac).
lproj() {
  mkdir -p "$APP/Contents/Resources/$1.lproj"
  cat > "$APP/Contents/Resources/$1.lproj/InfoPlist.strings"
}
lproj es <<'S'
"NSBluetoothAlwaysUsageDescription" = "MagicDock avisa cuando se conectan o desconectan tus auriculares y otros dispositivos Bluetooth.";
"NSDownloadsFolderUsageDescription" = "MagicDock mira la carpeta Descargas para enseñar el progreso de tus descargas.";
"NSDesktopFolderUsageDescription" = "MagicDock mira dónde se guardan tus capturas de pantalla para enseñarte la última.";
"NSAppleEventsUsageDescription" = "MagicDock lee la canción que suena y controla la reproducción en Música y Spotify.";
S
lproj en <<'S'
"NSBluetoothAlwaysUsageDescription" = "MagicDock tells you when your headphones and other Bluetooth devices connect or disconnect.";
"NSDownloadsFolderUsageDescription" = "MagicDock watches the Downloads folder to show the progress of your downloads.";
"NSDesktopFolderUsageDescription" = "MagicDock watches where your screenshots are saved to show you the latest one.";
"NSAppleEventsUsageDescription" = "MagicDock reads the song that is playing and controls playback in Music and Spotify.";
S
lproj it <<'S'
"NSBluetoothAlwaysUsageDescription" = "MagicDock ti avvisa quando le cuffie e altri dispositivi Bluetooth si connettono o disconnettono.";
"NSDownloadsFolderUsageDescription" = "MagicDock controlla la cartella Download per mostrare l'avanzamento dei tuoi download.";
"NSDesktopFolderUsageDescription" = "MagicDock controlla dove vengono salvate le istantanee per mostrarti l'ultima.";
"NSAppleEventsUsageDescription" = "MagicDock legge il brano in riproduzione e controlla la riproduzione in Musica e Spotify.";
S

codesign --force --deep --sign - "$APP"
echo "Built $APP"

if [[ "${1:-}" == "--instalar" ]]; then
  pkill -f "MagicDock.app/Contents/MacOS/MagicDock" || true
  rm -rf /Applications/MagicDock.app
  cp -R "$APP" /Applications/MagicDock.app
  # Recién cerrada, a veces macOS tarda un momento en dejar abrirla otra vez.
  sleep 1
  open /Applications/MagicDock.app || { sleep 2; open /Applications/MagicDock.app; }
  echo "Instalada en /Applications/MagicDock.app"
fi
