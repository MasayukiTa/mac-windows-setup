#!/bin/bash
# setup.sh --dry-run が何も変えないことを確かめるテスト。
# 使い方: bash tests/dryrun_test.sh [setup.sh のパス]
# - brew / sudo / open / killall / xcode-select / osascript / defaults(write系) / curl / cp / mkdir / chmod などを
#   記録だけするダミーに差し替え、dry-run 中に 1 回も呼ばれないことを確かめる
# - HOME を空のフォルダにした場合（新しい Mac の想定）と、実際の HOME の場合の両方で走らせ、
#   実際の HOME の設定ファイルが前後で変わらないことを確かめる
set -u
HERE=$(cd "$(dirname "$0")/.." && pwd)
SCRIPT=${1:-$HERE/setup.sh}
WORK=$(mktemp -d "${TMPDIR:-/tmp}/mws-test.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
LOG=$WORK/calls.log; : > "$LOG"
mkdir -p "$WORK/stub" "$WORK/emptyhome"

# 変更する可能性のあるコマンドはすべて「呼ばれたら記録する」ダミーにする
for c in brew sudo open killall xcode-select osascript curl cp mv mkdir chmod ln rm sed launchctl pmset hs xcodebuild softwareupdate; do
  printf '#!/bin/bash\necho "%s $*" >> "%s"\nexit 0\n' "$c" "$LOG" > "$WORK/stub/$c"
  chmod +x "$WORK/stub/$c"
done
# defaults は read / read-type / domains だけ本物に通し、それ以外（write / delete / import）は記録する
cat > "$WORK/stub/defaults" <<EOF
#!/bin/bash
case "\$1" in read|read-type|domains|export) exec /usr/bin/defaults "\$@" ;; esac
echo "defaults \$*" >> "$LOG"; exit 0
EOF
chmod +x "$WORK/stub/defaults"
# sed は読み取り（-i なし）だけ本物に通す
cat > "$WORK/stub/sed" <<EOF
#!/bin/bash
for a in "\$@"; do case "\$a" in -i*) echo "sed \$*" >> "$LOG"; exit 0;; esac; done
exec /usr/bin/sed "\$@"
EOF
chmod +x "$WORK/stub/sed"

sum() { for f in "$HOME/.config/karabiner/karabiner.json" "$HOME/.hammerspoon/init.lua" "$HOME/llm/kill_front.sh" "$HOME/llm/dock_pin.py" "$HOME/.zprofile"; do
  [ -f "$f" ] && /sbin/md5 -q "$f" || echo "none $f"; done; }

fail=0
before=$(sum)

echo "== 1) 空の HOME（新しい Mac の想定）"
HOME="$WORK/emptyhome" PATH="$WORK/stub:$PATH" /bin/bash "$SCRIPT" --dry-run < /dev/null > "$WORK/out1.txt" 2>&1
rc=$?
[ $rc -eq 0 ] || { echo "NG: 終了コード $rc"; fail=1; }
[ -z "$(ls -A "$WORK/emptyhome")" ] || { echo "NG: 空の HOME に何か作られた: $(ls -A "$WORK/emptyhome")"; fail=1; }
grep -q "DRY-RUN" "$WORK/out1.txt" || { echo "NG: 出力に DRY-RUN の表示がない"; fail=1; }
grep -q "karabiner" "$WORK/out1.txt" || { echo "NG: 出力に karabiner の手順がない"; fail=1; }

echo "== 2) 実際の HOME"
PATH="$WORK/stub:$PATH" /bin/bash "$SCRIPT" --dry-run < /dev/null > "$WORK/out2.txt" 2>&1
rc=$?
[ $rc -eq 0 ] || { echo "NG: 終了コード $rc"; fail=1; }

after=$(sum)
[ "$before" = "$after" ] || { echo "NG: 実際の設定ファイルが変わった"; fail=1; }
if [ -s "$LOG" ]; then echo "NG: dry-run 中に変更系のコマンドが呼ばれた:"; cat "$LOG"; fail=1; fi

echo "---- 出力（空の HOME） ----"; cat "$WORK/out1.txt"
echo "---- 出力（実際の HOME） ----"; cat "$WORK/out2.txt"
[ $fail -eq 0 ] && echo "PASS" || echo "FAIL"
exit $fail
