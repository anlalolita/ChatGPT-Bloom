#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
echo "ChatGPT Bloom — macOS 安装器"
if [[ "$(uname -s)" != Darwin ]]; then echo "请在 Mac 上运行。"; exit 1; fi
if ! /usr/bin/xcode-select -p >/dev/null 2>&1; then
  echo "首次安装需要 Apple 命令行开发工具。即将打开系统安装窗口。"
  /usr/bin/xcode-select --install || true
  echo "系统工具安装完成后，请重新运行此安装器。"
  exit 1
fi
if [[ ! -f Launcher.swift || ! -f Info.plist ]]; then
  echo "请先完整解压 ZIP。"; exit 1
fi
dest="$HOME/Applications/ChatGPT Bloom.app"
mkdir -p "$HOME/Applications"
stage="$(mktemp -d "$HOME/Applications/.bloom-build.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/ChatGPT Bloom.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/Info.plist"
if [[ -s Bloom.mp4 ]]; then cp Bloom.mp4 "$app/Contents/Resources/Bloom.mp4"; fi
/usr/bin/plutil -lint "$app/Contents/Info.plist"
echo "正在本机编译适合这台 Mac 的启动器…"
MACOSX_DEPLOYMENT_TARGET=13.0 /usr/bin/swiftc -swift-version 5 -O -framework AppKit -framework AVFoundation -framework QuartzCore Launcher.swift -o "$app/Contents/MacOS/BloomLauncher"
/usr/bin/codesign --force --sign - "$app"
/usr/bin/codesign --verify --strict "$app"
movieDir="$HOME/Movies/ChatGPT-Bloom"
mkdir -p "$movieDir"
if [[ -s Bloom.mp4 && ! -e "$movieDir/opening.mp4" && ! -L "$movieDir/opening.mp4" ]]; then
  cp Bloom.mp4 "$movieDir/opening.mp4"
fi
backup=""
if [[ -e "$dest" ]]; then
  backup="$HOME/Applications/.Bloom-backup-$(date +%s)-$$"
  mv "$dest" "$backup"
fi
if ! mv "$app" "$dest"; then
  if [[ -n "$backup" ]]; then mv "$backup" "$dest"; fi
  exit 1
fi
# Keep the existing preference domain and saved client selection.
echo "当前版本：$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$dest/Contents/Info.plist")"
echo "动画文件：$movieDir/opening.mp4"
if [[ -n "$backup" ]]; then echo "旧版备份：$backup"; fi
echo "安装完成：$dest"
echo "请将该 App 拖入 Dock。若未提供影片，请将自己的 MP4 放入上述动画路径。"
/usr/bin/open -R "$dest"
