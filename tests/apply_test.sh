#!/bin/bash
# setup.sh --yes を空のホーム（一時フォルダ）に向けて実際に走らせ、ファイルの配置と「何度実行しても壊れない」ことを確かめるテスト。
# brew / sudo / open / killall / xcode-select / defaults（書き込み）などは記録だけのダミーにする
# （defaults は HOME を無視して本物の設定を書き換えるため、ダミーのままにする）。cp・mv・mkdir・chmod は本物を使う。
# 使い方: bash tests/apply_test.sh
set -u
HERE=$(cd "$(dirname "$0")/.." && pwd)
WORK=$(mktemp -d "${TMPDIR:-/tmp}/mws-apply.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
H="$WORK/home"; mkdir -p "$H" "$WORK/stub"
LOG=$WORK/calls.log; : > "$LOG"
for c in brew sudo open killall xcode-select osascript curl launchctl pmset hs xcodebuild softwareupdate; do
  printf '#!/bin/bash\necho "%s $*" >> "%s"\nexit 0\n' "$c" "$LOG" > "$WORK/stub/$c"; chmod +x "$WORK/stub/$c"
done
cat > "$WORK/stub/defaults" <<EOF
#!/bin/bash
case "\$1" in read|read-type|domains|export) exec /usr/bin/defaults "\$@" ;; esac
echo "defaults \$*" >> "$LOG"; exit 0
EOF
chmod +x "$WORK/stub/defaults"

run() { HOME="$H" PATH="$WORK/stub:$PATH" /bin/bash "$HERE/setup.sh" --yes < /dev/null > "$WORK/out$1.txt" 2>&1; }
fail=0; ng() { echo "NG: $*"; fail=1; }
baks() { find "$H" -name '*.bak-*' | wc -l | tr -d ' '; }

echo "== 1 回目"
run 1
for f in llm/kill_front.sh llm/dock_pin.py .config/karabiner/karabiner.json .hammerspoon/init.lua .zprofile; do
  [ -f "$H/$f" ] || ng "$f が置かれていない"
done
[ "$(stat -f %Lp "$H/llm/kill_front.sh")" = 700 ] || ng "kill_front.sh が 700 でない"
grep -q "__HOME__" "$H/.config/karabiner/karabiner.json" && ng "karabiner.json に __HOME__ が残っている"
grep -q "$H/llm/kill_front.sh" "$H/.config/karabiner/karabiner.json" || ng "karabiner.json のパスが置き換わっていない"
plutil -convert xml1 -o /dev/null "$H/.config/karabiner/karabiner.json" || ng "karabiner.json が壊れている"
xattr "$H/llm/kill_front.sh" | grep -q quarantine && ng "kill_front.sh に quarantine が付いている"
[ "$(baks)" = 0 ] || ng "1 回目でバックアップができた"

echo "== 2 回目（何も変わらないはず）"
run 2
for s in 2 4 5; do grep -q "\[$s/10\]" "$WORK/out2.txt" || ng "手順 $s の見出しがない"; done
n=$(grep -c "✓ 済み" "$WORK/out2.txt"); [ "$n" -ge 4 ] || ng "2 回目の「済み」が少ない（$n）"
grep -A3 "\[4/10\]" "$WORK/out2.txt" | grep -q "済み" || ng "2 回目の手順 4 が済みでない"
grep -A3 "\[5/10\]" "$WORK/out2.txt" | grep -q "済み" || ng "2 回目の手順 5 が済みでない"
[ "$(baks)" = 0 ] || ng "2 回目でバックアップができた"
[ "$(grep -c 'brew shellenv' "$H/.zprofile")" = 1 ] || ng ".zprofile に brew の行が重複した"

echo "== 3 回目（init.lua を書き換えておく → バックアップが 1 つだけできるはず）"
echo "-- changed" >> "$H/.hammerspoon/init.lua"
run 3
[ "$(baks)" = 1 ] || ng "バックアップの数が $(baks)"
cmp -s "$HERE/files/hammerspoon/init.lua" "$H/.hammerspoon/init.lua" || ng "init.lua が元に戻っていない"

[ $fail -eq 0 ] && echo "PASS" || { echo "---- 1 回目の出力 ----"; cat "$WORK/out1.txt"; echo "FAIL"; }
exit $fail
