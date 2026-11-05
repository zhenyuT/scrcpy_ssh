#!/bin/zsh
set -eu
cd "${0:A:h:h}"
./build.sh
version=$(/usr/bin/plutil -extract CFBundleShortVersionString raw resources/Info.plist)
output="$PWD/dist/scrcpy_ssh-$version.zip"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent dist/scrcpy_ssh.app "$output"
print -r -- "$output"
