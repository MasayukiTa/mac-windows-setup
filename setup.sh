#!/bin/bash
# 新しい macOS（Apple Silicon / 日本語環境）を Windows JIS キーボード向けにセットアップするスクリプト
set -u

HERE=$(cd "$(dirname "$0")" && pwd)
FILES_DIR="$HERE/files"

DRY_RUN=0
ASSUME_YES=0
WITH_SYSTEM=0

# 結果集計用カウンタ
CNT_DONE=0
CNT_ALREADY=0
CNT_SKIP=0
CNT_FAIL=0
CNT_DRYRUN=0
FAILED_STEPS=()

STEP_NUM=0
TOTAL_STEPS=10
SUDO_READY=0

usage() {
  cat <<'EOF'
使い方: bash setup.sh [オプション]

新しい macOS を Windows JIS キーボード向けの環境へセットアップします。
何度実行しても安全なように、各手順で現在の状態を確認し、済んでいる手順は自動で飛ばします。

オプション:
  --dry-run   何も変更せず、各手順の状態確認と実行予定の内容だけを表示します
  --yes       確認を聞かずにすべての手順を実行します
  --system    オプションのシステム設定（ファイアウォール・自動更新・電源設定）も対象に含めます
  -h, --help  このヘルプを表示します
EOF
}

# 引数解析
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run)
      DRY_RUN=1
      ;;
    --yes)
      ASSUME_YES=1
      ;;
    --system)
      WITH_SYSTEM=1
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "エラー: 不明なオプションです: $1" >&2
      echo "" >&2
      usage >&2
      exit 1
      ;;
  esac
  shift
done

if [ "$WITH_SYSTEM" -eq 1 ]; then
  TOTAL_STEPS=13
fi

# 対話実行時はターミナル（TTY）必須
if [ "$DRY_RUN" -eq 0 ] && [ "$ASSUME_YES" -eq 0 ] && [ ! -t 0 ]; then
  echo "エラー: このスクリプトは「ターミナル」から対話的に実行してください（確認なし実行は --yes、確認のみは --dry-run を指定できます）。" >&2
  exit 1
fi

# まとめ出力
print_summary() {
  echo ""
  echo "=== 実行結果のまとめ ==="
  if [ "$DRY_RUN" -eq 1 ]; then
    echo "  済み: ${CNT_ALREADY} / 実行予定(DRY-RUN): ${CNT_DRYRUN}"
  else
    echo "  実行: ${CNT_DONE} / 済み: ${CNT_ALREADY} / 飛ばし: ${CNT_SKIP} / 失敗: ${CNT_FAIL}"
  fi
  if [ "${#FAILED_STEPS[@]}" -gt 0 ]; then
    echo "  失敗した手順:"
    local item
    for item in "${FAILED_STEPS[@]}"; do
      echo "    ✗ ${item}"
    done
    echo "✗ の手順は、もう一度 bash setup.sh を実行すればやり直せます。"
  fi
}

# 手順の見出しと説明を表示
step_header() {
  local title="$1"
  local desc="$2"
  STEP_NUM=$((STEP_NUM + 1))
  echo ""
  echo "== [${STEP_NUM}/${TOTAL_STEPS}] ${title}"
  echo "  ${desc}"
}

mark_already() {
  echo "  ✓ 済み: $1"
  CNT_ALREADY=$((CNT_ALREADY + 1))
}

mark_done() {
  echo "  ✓ 完了: $1"
  CNT_DONE=$((CNT_DONE + 1))
}

mark_fail() {
  local title="$1"
  local reason="$2"
  echo "  ✗ 失敗: ${reason}"
  CNT_FAIL=$((CNT_FAIL + 1))
  FAILED_STEPS+=("$title")
}

# 実行コマンドを表示し、必要ならユーザーに確認する
# 戻り値: 0=実行する, 1=飛ばす, 2=DRY-RUN
show_and_confirm() {
  local cmds="$1"
  if [ "$DRY_RUN" -eq 1 ]; then
    echo "  → (DRY-RUN) 実行する内容: ${cmds}"
    CNT_DRYRUN=$((CNT_DRYRUN + 1))
    return 2
  fi

  echo "  実行するコマンド:"
  local line
  while IFS= read -r line; do
    echo "    ${line}"
  done <<EOF
${cmds}
EOF

  if [ "$ASSUME_YES" -eq 1 ]; then
    return 0
  fi

  local ans=""
  while true; do
    printf '  実行しますか？ [Enter/y=実行, s=飛ばす, q=やめる] '
    ans=""
    if ! read -r ans; then
      ans="q"
    fi
    case "$ans" in
      ""|y|Y|yes|YES)
        return 0
        ;;
      s|S)
        echo "  - 飛ばしました"
        CNT_SKIP=$((CNT_SKIP + 1))
        return 1
        ;;
      q|Q)
        echo "  セットアップを中断しました。"
        print_summary
        exit 0
        ;;
      *)
        echo "  Enter / y / s / q のいずれかを入力してください。"
        ;;
    esac
  done
}

# 必要になった時点で一度だけ sudo 認証を行う
ensure_sudo() {
  if [ "$DRY_RUN" -eq 1 ]; then
    return 0
  fi
  if [ "$SUDO_READY" -eq 1 ]; then
    return 0
  fi
  echo "  Mac のパスワードを入力してください（画面には表示されません）"
  if sudo -v; then
    SUDO_READY=1
    return 0
  fi
  echo "  ✗ パスワード認証に失敗しました。"
  return 1
}

# 既存ファイルの内容が異なる場合にタイムスタンプ付きで退避する
backup_file() {
  local target="$1"
  if [ -e "$target" ] || [ -L "$target" ]; then
    local ts
    ts=$(date '+%Y%m%d-%H%M%S')
    local bak="${target}.bak-${ts}"
    if mv "$target" "$bak"; then
      echo "  既存ファイルを退避しました: ${bak}"
      return 0
    fi
    return 1
  fi
  return 0
}

# defaults の現在値が期待値と一致するか確認する（bool の true=1, false=0）
check_default() {
  local domain="$1"
  local key="$2"
  local type="$3"
  local value="$4"
  local expected="$value"

  if [ "$type" = "bool" ]; then
    case "$value" in
      true|TRUE|1) expected="1" ;;
      false|FALSE|0) expected="0" ;;
    esac
  fi

  local cur=""
  if ! cur=$(defaults read "$domain" "$key" 2>/dev/null); then
    return 1
  fi
  [ "$cur" = "$expected" ]
}

# defaults を必要なときだけ書き換える
set_default() {
  local domain="$1"
  local key="$2"
  local type="$3"
  local value="$4"

  if check_default "$domain" "$key" "$type" "$value"; then
    return 0
  fi
  defaults write "$domain" "$key" "-${type}" "$value"
}

# Karabiner の設定ファイルが期待内容と一致するか確認する（XML 正規化比較にも対応）
karabiner_matches() {
  local src="$1"
  local target="$2"

  [ -f "$src" ] || return 1
  [ -f "$target" ] || return 1

  if sed "s#__HOME__#$HOME#g" "$src" | cmp -s - "$target"; then
    return 0
  fi

  local rendered_xml=""
  local target_xml=""
  if ! rendered_xml=$(sed "s#__HOME__#$HOME#g" "$src" | plutil -convert xml1 -o - - 2>/dev/null); then
    return 1
  fi
  if ! target_xml=$(plutil -convert xml1 -o - "$target" 2>/dev/null); then
    return 1
  fi
  [ -n "$rendered_xml" ] && [ "$rendered_xml" = "$target_xml" ]
}

# ------------------------------------------------------------
# 手順 1: 開発ツール（Command Line Tools）
# ------------------------------------------------------------
step_01_clt() {
  local title="開発ツール（Command Line Tools）"
  step_header "$title" "Homebrew などの導入に必要な Apple の Command Line Tools を確認・導入します。"

  local need_clt=0
  local need_license=0
  if ! /usr/bin/xcode-select -p >/dev/null 2>&1; then
    need_clt=1
  fi
  if [ -d "/Applications/Xcode.app" ] && ! /usr/bin/xcodebuild -license check >/dev/null 2>&1; then
    need_license=1
  fi

  if [ "$need_clt" -eq 0 ] && [ "$need_license" -eq 0 ]; then
    mark_already "Command Line Tools はインストール済みです"
    return 0
  fi

  local cmds=""
  if [ "$need_clt" -eq 1 ]; then
    cmds="xcode-select --install"
  fi
  if [ "$need_license" -eq 1 ]; then
    if [ -n "$cmds" ]; then
      cmds="${cmds} && sudo xcodebuild -license accept"
    else
      cmds="sudo xcodebuild -license accept"
    fi
  fi

  show_and_confirm "$cmds" || return 0

  local step_ok=1
  if [ "$need_clt" -eq 1 ]; then
    xcode-select --install >/dev/null 2>&1 || true
    if [ "$ASSUME_YES" -eq 1 ]; then
      echo "  ※ --yes モードではインストール完了の待機ができません。画面の確認で「インストール」を押し、完了後に再度 bash setup.sh を実行してください。"
      step_ok=0
    else
      echo "  画面に出た確認で『インストール』を押し、終わるまで待ってから Enter を押してください"
      local dummy=""
      read -r dummy || true
      if ! /usr/bin/xcode-select -p >/dev/null 2>&1; then
        echo "  Command Line Tools のインストール完了を確認できませんでした。"
        step_ok=0
      fi
    fi
  fi

  if [ "$need_license" -eq 1 ]; then
    if ensure_sudo; then
      sudo xcodebuild -license accept || step_ok=0
    else
      step_ok=0
    fi
  fi

  if [ "$step_ok" -eq 1 ]; then
    mark_done "開発ツールの準備が完了しました"
  else
    mark_fail "$title" "開発ツールの導入またはライセンス同意が完了しませんでした"
  fi
}

# ------------------------------------------------------------
# 手順 2: Homebrew
# ------------------------------------------------------------
step_02_homebrew() {
  local title="Homebrew"
  local brew_bin="/opt/homebrew/bin/brew"
  local zprofile="$HOME/.zprofile"
  local zprofile_line='[ -x /opt/homebrew/bin/brew ] && eval "$(/opt/homebrew/bin/brew shellenv)"'

  step_header "$title" "アプリのインストールに使うパッケージ管理ツール Homebrew を導入し、~/.zprofile に読み込み設定を追加します。"

  local has_brew=0
  local has_zprofile=0
  if [ -x "$brew_bin" ]; then
    has_brew=1
    # 後続手順で brew を見つけられるように（DRY-RUN 時も含めて）環境変数を反映
    eval "$("$brew_bin" shellenv)"
  fi
  if [ -f "$zprofile" ] && grep -q 'brew shellenv' "$zprofile" 2>/dev/null; then
    has_zprofile=1
  fi

  if [ "$has_brew" -eq 1 ] && [ "$has_zprofile" -eq 1 ]; then
    mark_already "Homebrew は導入済みで、~/.zprofile への設定も完了しています"
    return 0
  fi

  local cmds=""
  if [ "$has_brew" -eq 0 ]; then
    cmds='NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"'
  fi
  if [ "$has_zprofile" -eq 0 ]; then
    local zcmd="printf '%s\n' '${zprofile_line}' >> ~/.zprofile"
    if [ -n "$cmds" ]; then
      cmds="${cmds} && ${zcmd}"
    else
      cmds="$zcmd"
    fi
  fi

  show_and_confirm "$cmds" || return 0

  local step_ok=1
  if [ "$has_brew" -eq 0 ]; then
    if ensure_sudo; then
      if ! NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"; then
        step_ok=0
      fi
    else
      step_ok=0
    fi
  fi

  if [ -x "$brew_bin" ]; then
    eval "$("$brew_bin" shellenv)"
    if [ "$has_zprofile" -eq 0 ]; then
      if ! printf '%s\n' "$zprofile_line" >> "$zprofile"; then
        step_ok=0
      fi
    fi
  else
    step_ok=0
  fi

  if [ "$step_ok" -eq 1 ]; then
    mark_done "Homebrew の導入と ~/.zprofile の設定が完了しました"
  else
    mark_fail "$title" "Homebrew の導入または ~/.zprofile の更新に失敗しました"
  fi
}

# ------------------------------------------------------------
# 手順 3: アプリを入れる
# ------------------------------------------------------------
step_03_apps() {
  local title="アプリを入れる"
  step_header "$title" "Karabiner-Elements・Hammerspoon・AltTab・Rectangle のうち未導入のアプリを Homebrew でインストールします。"

  local missing_casks=()
  [ -d "/Applications/Karabiner-Elements.app" ] || missing_casks+=("karabiner-elements")
  [ -d "/Applications/Hammerspoon.app" ] || missing_casks+=("hammerspoon")
  [ -d "/Applications/AltTab.app" ] || missing_casks+=("alt-tab")
  [ -d "/Applications/Rectangle.app" ] || missing_casks+=("rectangle")

  if [ "${#missing_casks[@]}" -eq 0 ]; then
    mark_already "4つのアプリ（Karabiner-Elements / Hammerspoon / AltTab / Rectangle）はすべて導入済みです"
    return 0
  fi

  local cmds=""
  local c
  for c in "${missing_casks[@]}"; do
    if [ -n "$cmds" ]; then
      cmds="${cmds} && brew install --cask ${c}"
    else
      cmds="brew install --cask ${c}"
    fi
  done

  show_and_confirm "$cmds" || return 0

  if ! command -v brew >/dev/null 2>&1; then
    mark_fail "$title" "brew コマンドが見つかりません。先に手順 2（Homebrew）を実行してください"
    return 0
  fi

  local step_ok=1
  for c in "${missing_casks[@]}"; do
    echo "  インストール中: ${c}"
    if ! brew install --cask "$c"; then
      step_ok=0
    fi
  done

  if [ "$step_ok" -eq 1 ]; then
    mark_done "不足していたアプリをインストールしました"
  else
    mark_fail "$title" "一部アプリのインストールに失敗しました"
  fi
}

# ------------------------------------------------------------
# 手順 4: 補助スクリプトを ~/llm に置く
# ------------------------------------------------------------
step_04_llm_scripts() {
  local title="補助スクリプトを ~/llm に置く"
  local src_kill="$FILES_DIR/llm/kill_front.sh"
  local src_dock="$FILES_DIR/llm/dock_pin.py"
  local dst_dir="$HOME/llm"
  local dst_kill="$dst_dir/kill_front.sh"
  local dst_dock="$dst_dir/dock_pin.py"

  step_header "$title" "Karabiner などから呼び出す補助スクリプト（kill_front.sh / dock_pin.py）を ~/llm に配置します。"

  local kill_ok=0
  local dock_ok=0
  if [ -f "$src_kill" ] && [ -f "$dst_kill" ] && [ -x "$dst_kill" ] && cmp -s "$src_kill" "$dst_kill"; then
    kill_ok=1
  fi
  if [ -f "$src_dock" ] && [ -f "$dst_dock" ] && cmp -s "$src_dock" "$dst_dock"; then
    dock_ok=1
  fi

  if [ "$kill_ok" -eq 1 ] && [ "$dock_ok" -eq 1 ]; then
    mark_already "~/llm/kill_front.sh と ~/llm/dock_pin.py は配置済みです"
    return 0
  fi

  local cmds="mkdir -p \"\$HOME/llm\" && cp files/llm/kill_front.sh files/llm/dock_pin.py \"\$HOME/llm/\" && chmod 700 \"\$HOME/llm/kill_front.sh\" && chmod 644 \"\$HOME/llm/dock_pin.py\""
  show_and_confirm "$cmds" || return 0

  if [ ! -f "$src_kill" ] || [ ! -f "$src_dock" ]; then
    mark_fail "$title" "配布ファイル（files/llm/ 以下）が見つかりません"
    return 0
  fi

  local step_ok=1
  mkdir -p "$dst_dir" || step_ok=0

  if [ "$step_ok" -eq 1 ]; then
    if [ ! -f "$dst_kill" ] || ! cmp -s "$src_kill" "$dst_kill"; then
      backup_file "$dst_kill" || step_ok=0
      cat "$src_kill" > "$dst_kill" || step_ok=0
    fi
    chmod 700 "$dst_kill" || step_ok=0

    if [ ! -f "$dst_dock" ] || ! cmp -s "$src_dock" "$dst_dock"; then
      backup_file "$dst_dock" || step_ok=0
      cat "$src_dock" > "$dst_dock" || step_ok=0
    fi
    chmod 644 "$dst_dock" || step_ok=0
  fi

  if [ "$step_ok" -eq 1 ]; then
    mark_done "補助スクリプトを ~/llm に配置しました"
  else
    mark_fail "$title" "補助スクリプトの配置に失敗しました"
  fi
}

# ------------------------------------------------------------
# 手順 5: Karabiner の設定
# ------------------------------------------------------------
step_05_karabiner() {
  local title="Karabiner の設定"
  local src="$FILES_DIR/karabiner/karabiner.json"
  local dst_dir="$HOME/.config/karabiner"
  local dst="$dst_dir/karabiner.json"

  step_header "$title" "Windows JIS キーボード向けのキー設定を ~/.config/karabiner/karabiner.json に配置します（__HOME__ を実際のホームパスへ置換します）。"

  if karabiner_matches "$src" "$dst"; then
    mark_already "~/.config/karabiner/karabiner.json はすでに最新の設定です"
    return 0
  fi

  local cmds="mkdir -p \"\$HOME/.config/karabiner\" && sed \"s#__HOME__#\$HOME#g\" files/karabiner/karabiner.json > \"\$HOME/.config/karabiner/karabiner.json\""
  show_and_confirm "$cmds" || return 0

  if [ ! -f "$src" ]; then
    mark_fail "$title" "配布ファイル files/karabiner/karabiner.json が見つかりません"
    return 0
  fi

  local step_ok=1
  mkdir -p "$dst_dir" || step_ok=0
  if [ "$step_ok" -eq 1 ]; then
    backup_file "$dst" || step_ok=0
  fi
  if [ "$step_ok" -eq 1 ]; then
    if ! sed "s#__HOME__#$HOME#g" "$src" > "$dst"; then
      step_ok=0
    fi
  fi

  if [ "$step_ok" -eq 1 ]; then
    mark_done "Karabiner の設定を配置しました（Karabiner 起動中であれば自動で再読み込みされます）"
  else
    mark_fail "$title" "Karabiner の設定配置に失敗しました"
  fi
}

# ------------------------------------------------------------
# 手順 6: Hammerspoon の設定
# ------------------------------------------------------------
step_06_hammerspoon() {
  local title="Hammerspoon の設定"
  local src="$FILES_DIR/hammerspoon/init.lua"
  local dst_dir="$HOME/.hammerspoon"
  local dst="$dst_dir/init.lua"

  step_header "$title" "Hammerspoon の初回起動前設定（メニューバー・Dock 非表示、クラッシュ送信オフ）と ~/.hammerspoon/init.lua を配置します。"

  local all_ok=1
  check_default org.hammerspoon.Hammerspoon MJShowMenuIconKey bool false || all_ok=0
  check_default org.hammerspoon.Hammerspoon MJShowDockIconKey bool false || all_ok=0
  check_default org.hammerspoon.Hammerspoon HSUploadCrashData bool false || all_ok=0
  if [ ! -f "$src" ] || [ ! -f "$dst" ] || ! cmp -s "$src" "$dst"; then
    all_ok=0
  fi

  if [ "$all_ok" -eq 1 ]; then
    mark_already "Hammerspoon の defaults と ~/.hammerspoon/init.lua は設定済みです"
    return 0
  fi

  local cmds="defaults write org.hammerspoon.Hammerspoon MJShowMenuIconKey -bool false && defaults write org.hammerspoon.Hammerspoon MJShowDockIconKey -bool false && defaults write org.hammerspoon.Hammerspoon HSUploadCrashData -bool false && mkdir -p \"\$HOME/.hammerspoon\" && cp files/hammerspoon/init.lua \"\$HOME/.hammerspoon/init.lua\""
  show_and_confirm "$cmds" || return 0

  if [ ! -f "$src" ]; then
    mark_fail "$title" "配布ファイル files/hammerspoon/init.lua が見つかりません"
    return 0
  fi

  local step_ok=1
  set_default org.hammerspoon.Hammerspoon MJShowMenuIconKey bool false || step_ok=0
  set_default org.hammerspoon.Hammerspoon MJShowDockIconKey bool false || step_ok=0
  set_default org.hammerspoon.Hammerspoon HSUploadCrashData bool false || step_ok=0

  if [ ! -f "$dst" ] || ! cmp -s "$src" "$dst"; then
    mkdir -p "$dst_dir" || step_ok=0
    if [ "$step_ok" -eq 1 ]; then
      backup_file "$dst" || step_ok=0
      cat "$src" > "$dst" || step_ok=0
    fi
  fi

  if [ "$step_ok" -eq 1 ]; then
    mark_done "Hammerspoon の設定を反映しました"
  else
    mark_fail "$title" "Hammerspoon の設定反映に失敗しました"
  fi
}

# ------------------------------------------------------------
# 手順 7: キーボード・マウス・スクリーンショットの設定 (defaults)
# ------------------------------------------------------------
step_07_macos_defaults() {
  local title="キーボード・マウス・スクリーンショットの設定"
  local ss_dir="$HOME/Pictures/スクリーンショット"

  step_header "$title" "F1〜F12 を標準ファンクションキーにし、スクロール方向・スクリーンショット保存先・ウィンドウのタイル表示無効化を設定します。"
  echo "  ※ ナチュラルスクロールは既定のオンのままにします。マウスホイールの向きは Karabiner で反転するため、macOS 側をオフにすると二重に反転します。"

  local all_ok=1
  check_default -g com.apple.keyboard.fnState bool true || all_ok=0
  check_default -g com.apple.swipescrolldirection bool true || all_ok=0
  [ -d "$ss_dir" ] || all_ok=0
  check_default com.apple.screencapture location string "$ss_dir" || all_ok=0
  check_default com.apple.WindowManager EnableTilingByEdgeDrag bool false || all_ok=0
  check_default com.apple.WindowManager EnableTopTilingByEdgeDrag bool false || all_ok=0

  if [ "$all_ok" -eq 1 ]; then
    mark_already "キーボード・マウス・スクリーンショット・タイル表示の設定はすべて適用済みです"
    return 0
  fi

  local cmds="defaults write -g com.apple.keyboard.fnState -bool true && defaults write -g com.apple.swipescrolldirection -bool true && mkdir -p \"${ss_dir}\" && defaults write com.apple.screencapture location -string \"${ss_dir}\" && defaults write com.apple.WindowManager EnableTilingByEdgeDrag -bool false && defaults write com.apple.WindowManager EnableTopTilingByEdgeDrag -bool false && killall SystemUIServer"
  show_and_confirm "$cmds" || return 0

  local step_ok=1
  local ss_changed=0

  set_default -g com.apple.keyboard.fnState bool true || step_ok=0
  set_default -g com.apple.swipescrolldirection bool true || step_ok=0

  if [ ! -d "$ss_dir" ]; then
    mkdir -p "$ss_dir" || step_ok=0
    ss_changed=1
  fi
  if ! check_default com.apple.screencapture location string "$ss_dir"; then
    set_default com.apple.screencapture location string "$ss_dir" || step_ok=0
    ss_changed=1
  fi

  set_default com.apple.WindowManager EnableTilingByEdgeDrag bool false || step_ok=0
  set_default com.apple.WindowManager EnableTopTilingByEdgeDrag bool false || step_ok=0

  if [ "$ss_changed" -eq 1 ]; then
    killall SystemUIServer >/dev/null 2>&1 || true
  fi

  if [ "$step_ok" -eq 1 ]; then
    mark_done "キーボード・マウス・スクリーンショット・タイル表示を設定しました"
  else
    mark_fail "$title" "一部設定の書き込みに失敗しました"
  fi
}

# ------------------------------------------------------------
# 手順 8: Rectangle と AltTab の設定
# ------------------------------------------------------------
step_08_rectangle_alttab() {
  local title="Rectangle と AltTab の設定"
  step_header "$title" "Rectangle のショートカット・ログイン時起動・自動アップデートを設定します（AltTab は既定設定のままのため変更しません）。"

  local all_ok=1
  check_default com.knollsoft.Rectangle alternateDefaultShortcuts bool true || all_ok=0
  check_default com.knollsoft.Rectangle launchOnLogin bool true || all_ok=0
  check_default com.knollsoft.Rectangle SUEnableAutomaticChecks bool true || all_ok=0
  check_default com.knollsoft.Rectangle allowAnyShortcut bool true || all_ok=0

  if [ "$all_ok" -eq 1 ]; then
    mark_already "Rectangle の設定はすべて適用済みです"
    return 0
  fi

  local cmds="defaults write com.knollsoft.Rectangle alternateDefaultShortcuts -bool true && defaults write com.knollsoft.Rectangle launchOnLogin -bool true && defaults write com.knollsoft.Rectangle SUEnableAutomaticChecks -bool true && defaults write com.knollsoft.Rectangle allowAnyShortcut -bool true"
  show_and_confirm "$cmds" || return 0

  local step_ok=1
  set_default com.knollsoft.Rectangle alternateDefaultShortcuts bool true || step_ok=0
  set_default com.knollsoft.Rectangle launchOnLogin bool true || step_ok=0
  set_default com.knollsoft.Rectangle SUEnableAutomaticChecks bool true || step_ok=0
  set_default com.knollsoft.Rectangle allowAnyShortcut bool true || step_ok=0

  if [ "$step_ok" -eq 1 ]; then
    mark_done "Rectangle の設定を反映しました"
  else
    mark_fail "$title" "Rectangle の設定書き込みに失敗しました"
  fi
}

# ------------------------------------------------------------
# 手順 9: アプリを起動する
# ------------------------------------------------------------
step_09_launch_apps() {
  local title="アプリを起動する"
  step_header "$title" "導入済みのアプリ（Karabiner-Elements / Hammerspoon / AltTab / Rectangle）をバックグラウンドで起動します。"
  echo "  ※ 初回起動時には各アプリから権限の確認ダイアログが表示されます。画面の案内に従って許可してください（詳しくは README を参照）。"

  local existing_apps=()
  local app
  for app in "Karabiner-Elements" "Hammerspoon" "AltTab" "Rectangle"; do
    if [ -d "/Applications/${app}.app" ]; then
      existing_apps+=("$app")
    fi
  done

  if [ "${#existing_apps[@]}" -eq 0 ]; then
    if [ "$DRY_RUN" -eq 1 ]; then
      echo "  → (DRY-RUN) 実行する内容: （現在 /Applications に該当アプリがありません。手順 3 で導入後に open -g -a で起動します）"
      CNT_DRYRUN=$((CNT_DRYRUN + 1))
      return 0
    fi
    mark_fail "$title" "/Applications に対象アプリが見つかりません。先に手順 3 を実行してください"
    return 0
  fi

  local cmds=""
  for app in "${existing_apps[@]}"; do
    if [ -n "$cmds" ]; then
      cmds="${cmds} && open -g -a \"${app}\""
    else
      cmds="open -g -a \"${app}\""
    fi
  done

  show_and_confirm "$cmds" || return 0

  local step_ok=1
  for app in "${existing_apps[@]}"; do
    if ! open -g -a "$app"; then
      step_ok=0
    fi
  done

  if [ "$step_ok" -eq 1 ]; then
    mark_done "導入済みのアプリを起動しました"
  else
    mark_fail "$title" "一部アプリの起動に失敗しました"
  fi
}

# ------------------------------------------------------------
# 手順 10: 権限の画面を開く案内
# ------------------------------------------------------------
step_10_permissions() {
  local title="権限の画面を開く案内"
  step_header "$title" "各アプリが動作するために必要な macOS のシステム設定画面を順番に開きます。"
  echo "  以下の 3 か所で権限をオンにしてください:"
  echo "    1. 「ドライバ拡張機能」で Karabiner-DriverKit-VirtualHIDDevice をオン"
  echo "    2. 「入力監視」で karabiner_grabber と Karabiner-Core-Service をオン"
  echo "    3. 「システムとアプリの保護の上書き」で Hammerspoon・AltTab・Rectangle をオン"

  local url1="x-apple.systempreferences:com.apple.LoginItems-Settings.extension"
  local url2="x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
  local url3="x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
  local cmds="open \"${url1}\" && open \"${url2}\" && open \"${url3}\""

  show_and_confirm "$cmds" || return 0

  local dummy=""

  echo "  [1/3] 「ドライバ拡張機能」を開きます → Karabiner-DriverKit-VirtualHIDDevice をオンにしてください"
  open "$url1" >/dev/null 2>&1 || true
  if [ "$ASSUME_YES" -eq 0 ]; then
    printf '  設定できたら Enter を押してください（次の画面を開きます） '
    read -r dummy || true
  fi

  echo "  [2/3] 「入力監視」を開きます → karabiner_grabber と Karabiner-Core-Service をオンにしてください"
  open "$url2" >/dev/null 2>&1 || true
  if [ "$ASSUME_YES" -eq 0 ]; then
    printf '  設定できたら Enter を押してください（次の画面を開きます） '
    read -r dummy || true
  fi

  echo "  [3/3] 「システムとアプリの保護の上書き」を開きます → Hammerspoon・AltTab・Rectangle をオンにしてください"
  open "$url3" >/dev/null 2>&1 || true
  if [ "$ASSUME_YES" -eq 0 ]; then
    printf '  設定できたら Enter を押してください '
    read -r dummy || true
  fi

  mark_done "権限の設定画面を案内しました"
}

# ------------------------------------------------------------
# オプション手順 S1: ファイアウォールをオン
# ------------------------------------------------------------
step_s1_firewall() {
  local title="S1: ファイアウォールをオン"
  local fw="/usr/libexec/ApplicationFirewall/socketfilterfw"

  step_header "$title" "macOS のアプリケーションファイアウォールを有効にします（管理者権限が必要です）。"

  local fw_state=""
  fw_state=$("$fw" --getglobalstate 2>/dev/null || true)
  if printf '%s\n' "$fw_state" | grep -qi 'enabled'; then
    mark_already "ファイアウォールはすでにオンになっています"
    return 0
  fi

  local cmds="sudo ${fw} --setglobalstate on"
  show_and_confirm "$cmds" || return 0

  if ensure_sudo && sudo "$fw" --setglobalstate on; then
    mark_done "ファイアウォールをオンにしました"
  else
    mark_fail "$title" "ファイアウォールの有効化に失敗しました"
  fi
}

# ------------------------------------------------------------
# オプション手順 S2: macOS の自動インストールをオフ
# ------------------------------------------------------------
step_s2_auto_update() {
  local title="S2: macOS の自動インストールをオフ"
  local plist="/Library/Preferences/com.apple.SoftwareUpdate"
  local key="AutomaticallyInstallMacOSUpdates"

  step_header "$title" "macOS アップデートの自動インストールをオフにします（管理者権限が必要です）。"

  local cur=""
  cur=$(defaults read "$plist" "$key" 2>/dev/null || true)
  if [ "$cur" = "0" ]; then
    mark_already "macOS の自動インストールはすでにオフです"
    return 0
  fi

  local cmds="sudo defaults write ${plist} ${key} -bool false"
  show_and_confirm "$cmds" || return 0

  if ensure_sudo && sudo defaults write "$plist" "$key" -bool false; then
    mark_done "macOS の自動インストールをオフにしました"
  else
    mark_fail "$title" "自動インストールの設定変更に失敗しました"
  fi
}

# ------------------------------------------------------------
# オプション手順 S3: 停電後に自動起動・本体をスリープしない
# ------------------------------------------------------------
step_s3_power() {
  local title="S3: 停電後に自動起動・本体をスリープしない（デスクトップ Mac 向け）"
  step_header "$title" "停電復旧後の自動起動をオンにし、本体の自動スリープを無効にします。デスクトップ Mac 向けの設定のため、ノート型 Mac（MacBook）では飛ばしてください。"

  local pm_out=""
  pm_out=$(/usr/bin/pmset -g 2>/dev/null || true)
  if printf '%s\n' "$pm_out" | grep -qE '^ *autorestart +1' && printf '%s\n' "$pm_out" | grep -qE '^ *sleep +0'; then
    mark_already "autorestart=1 および sleep=0 はすでに設定済みです"
    return 0
  fi

  local cmds="sudo pmset -a autorestart 1 && sudo pmset -a sleep 0"
  show_and_confirm "$cmds" || return 0

  if ensure_sudo && sudo pmset -a autorestart 1 && sudo pmset -a sleep 0; then
    mark_done "停電後の自動起動とスリープ無効を設定しました"
  else
    mark_fail "$title" "電源設定（pmset）の変更に失敗しました"
  fi
}

# ------------------------------------------------------------
# メイン処理
# ------------------------------------------------------------
if [ "$DRY_RUN" -eq 1 ]; then
  echo "=== macOS Windows化セットアップ (DRY-RUN: 変更は一切行いません) ==="
else
  echo "=== macOS Windows化セットアップ ==="
fi

step_01_clt
step_02_homebrew
step_03_apps
step_04_llm_scripts
step_05_karabiner
step_06_hammerspoon
step_07_macos_defaults
step_08_rectangle_alttab
step_09_launch_apps
step_10_permissions

if [ "$WITH_SYSTEM" -eq 1 ]; then
  step_s1_firewall
  step_s2_auto_update
  step_s3_power
else
  echo ""
  echo "※ オプションのシステム設定（S1〜S3）は省略しました。実行するには --system を付けて起動してください。"
fi

print_summary

if [ "$DRY_RUN" -eq 1 ]; then
  exit 0
fi
if [ "$CNT_FAIL" -gt 0 ]; then
  exit 1
fi
exit 0

