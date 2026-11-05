#!/bin/zsh
set -eu
cd "${0:A:h:h}"
mkdir -p build
xcrun swift src/Icon.swift.script "$PWD/build/AppIcon.iconset"
iconutil -c icns build/AppIcon.iconset -o resources/AppIcon.icns
print -r -- "$PWD/resources/AppIcon.icns"
