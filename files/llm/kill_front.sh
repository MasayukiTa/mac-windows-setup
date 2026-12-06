#!/bin/zsh
# 前面のアプリを強制終了する（Windows の taskkill /F 相当）。Karabiner の Ctrl+Alt+F4 から呼ばれる。
a=$(/usr/bin/lsappinfo front)
pid=$(/usr/bin/lsappinfo info -only pid "$a" | grep -o 'pid = [0-9]*' | grep -o '[0-9]*$')
name=$(/bin/ps -p "$pid" -o comm= 2>/dev/null | sed 's#.*/##')
case "$name" in
  ""|loginwindow|WindowServer|Dock|SystemUIServer) exit 0 ;;   # システムの部品は落とさない
esac
kill -9 "$pid" && /usr/bin/osascript -e "display notification \"$name を強制終了しました\" with title \"強制終了\""
