#!/bin/zsh
set -eu
cd "${0:A:h}"
python3 scripts/fetch_adb.py
mkdir -p build dist
staging=$(mktemp -d "$PWD/build/compile.XXXXXX")
trap 'rm -rf -- "$staging"' EXIT
app="$staging/scrcpy_ssh.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
architecture="${SCRCPY_SSH_ARCH:-$(uname -m)}"
if [[ "$architecture" != arm64 && "$architecture" != x86_64 ]]; then
  print -u2 -r -- "Unsupported build architecture: $architecture"
  exit 1
fi
xcrun swiftc -swift-version 5 -target "$architecture-apple-macosx13.0" -O \
  -framework AppKit -framework Foundation \
  src/Model.swift src/RemoteADBInstaller.swift src/Connection.swift src/App.swift \
  -o "$app/Contents/MacOS/scrcpy_ssh"
cp resources/Info.plist "$app/Contents/Info.plist"
ditto resources/adb "$app/Contents/Resources/adb"
cp resources/AppIcon.icns "$app/Contents/Resources/"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
output="$PWD/dist/scrcpy_ssh.app"
if [[ -e "$output" ]]; then mv "$output" "$staging/previous.app"; fi
mv "$app" "$output"
print -r -- "$output"
