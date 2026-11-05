#!/bin/zsh
set -eu
cd "${0:A:h:h}"
install_dir="${SCRCPY_SSH_INSTALL_DIR:-/Applications}"
target="$install_dir/scrcpy_ssh.app"
if /usr/bin/pgrep -f '^.*/scrcpy_ssh.app/Contents/MacOS/scrcpy_ssh$' >/dev/null; then
  print -u2 -r -- '请先退出 scrcpy_ssh，再安装更新。'
  exit 1
fi
./build.sh
mkdir -p "$install_dir" build/install-backups
backup=''
if [[ -e "$target" ]]; then
  identifier=$(/usr/bin/plutil -extract CFBundleIdentifier raw "$target/Contents/Info.plist")
  [[ "$identifier" == local.scrcpy-ssh.desktop ]] || { print -u2 -r -- '目标位置存在其他应用，未覆盖。'; exit 1; }
  backup="$PWD/build/install-backups/scrcpy_ssh-$(date +%Y%m%d-%H%M%S).app"
  /usr/bin/ditto "$target" "$backup"
  rm -rf -- "$target"
fi
if /usr/bin/ditto dist/scrcpy_ssh.app "$target" && /usr/bin/codesign --verify --deep --strict "$target"; then
  print -r -- "已安装：$target"
  [[ -z "$backup" ]] || print -r -- "旧版备份：$backup"
else
  rm -rf -- "$target"
  [[ -z "$backup" ]] || /usr/bin/ditto "$backup" "$target"
  print -u2 -r -- '安装失败；如有旧版，已尝试恢复。'
  exit 1
fi
