# mac-windows-setup

新しい Mac を、Windows 用 JIS キーボードで Windows と同じ感覚で使えるようにする初期設定。
このフォルダを新しい Mac に持ってきて `setup.sh` を走らせ、途中で出る確認に OK を押していけば終わる。

## できあがる状態

| 押すキー（Windows 用キーボード） | 動き |
|---|---|
| Ctrl＋C / V / X / Z / A / S | コピー・貼り付けなど（Ctrl と ⌘ を入れ替え） |
| 無変換 / 変換・カタカナひらがな / 半角全角 | 英数 / かな / 切り替え |
| F1〜F12 | 普通のファンクションキー（F6〜F10 で日本語の変換） |
| Home / End（Ctrl 併用で文書の先頭・末尾） | 行頭・行末 |
| 左 Win 単独 | アプリ一覧（スタートメニュー代わり） |
| Win＋矢印 / Win＋Ctrl＋←→ | ウィンドウを左右半分・最大化（Rectangle）/ デスクトップ切り替え |
| Alt＋Tab | ウィンドウ切り替え（AltTab） |
| Alt＋F4 / Ctrl＋Alt＋F4 | アプリを終了 / 強制終了 |
| Ctrl＋Shift＋Esc | アクティビティモニタ（タスクマネージャー） |
| PrintScreen | スクリーンショット（保存先 `~/Pictures/スクリーンショット`） |
| F5 | ブラウザで再読み込み（ブラウザだけ） |
| Dock のアイコンを右クリック | 終了・強制終了などのメニュー（Hammerspoon） |
| マウスホイール | Windows と同じ向き |

注意: 物理 Ctrl が ⌘ になるので、**Spotlight は Ctrl＋Space**、ターミナルでコマンドを止める本来の Ctrl+C は **Win＋C**。

## 手順（新しい Mac で、上から順に）

### 0. 先に人がやること

1. Mac の初期設定を済ませ、Apple アカウントでログインする。
2. このリポジトリを zip でダウンロードし（GitHub の「Code」→「Download ZIP」）、ダブルクリックで展開する。
   ここでは `ダウンロード/mac-windows-setup-main` に展開されたものとして書く。
3. 「ターミナル」を開く（Spotlight で「ターミナル」）。

### 1. スクリプトを走らせる

まず、何が行われるかを確かめるだけの実行（何も変わらない）:

```bash
bash ~/Downloads/mac-windows-setup-main/setup.sh --dry-run
```

本番:

```bash
bash ~/Downloads/mac-windows-setup-main/setup.sh
```

- 各手順の前に、何をするかと実際のコマンドが表示される。**Enter（または y）で実行、s で飛ばす、q でやめる。**
  キーボードの設定が済むまでは Ctrl が効かないので、Enter だけで進められるようにしてある。
- 済んでいる手順は「✓ 済み」と出て飛ばされる。途中でやめても、失敗しても、**もう一度同じコマンドを打てば続きからやり直せる。**
- 上書きするファイルが元からあって中身が違うときは、`<ファイル名>.bak-日時` に退避してから置き換える。

### 2. 途中で人が押すもの（出てくる順）

| いつ | 出てくるもの | 押すもの |
|---|---|---|
| 手順 1（開発ツール） | 「コマンドライン・デベロッパツールをインストールしますか？」 | **インストール** → 同意する → 終わったらターミナルで Enter |
| 手順 1（Xcode を先に入れていた場合だけ） | パスワード | Mac のパスワードを入れて Enter（画面には出ない） |
| 手順 2（Homebrew） | パスワード | Mac のパスワードを入れて Enter |
| 手順 3（Karabiner のインストール） | パスワード（brew が聞く） | Mac のパスワード |
| 手順 9（アプリを起動） | Karabiner：「システム拡張機能がブロックされました」など | **システム設定を開く**（次の手順 10 でまとめてオンにする） |
| 手順 9 | Karabiner のキーボード設定アシスタント | キーボードの種類で **JIS** を選ぶ（出ないこともある） |
| 手順 9 | Hammerspoon：「アクセシビリティ（保護の上書き）を有効に」 | **Enable Accessibility** / システム設定を開く |
| 手順 9 | AltTab・Rectangle：権限を求める画面 | **システム設定を開く** |
| 手順 9 | Rectangle：「macOS のタイル表示と競合します」と出たら | **macOS 側を無効にする**（スクリプトでも切っているので、出ないこともある） |
| 手順 9 | Hammerspoon：「システムイベントを操作しようとしています」 | **OK** |
| 手順 10-1 | システム設定 → 一般 → ログイン項目と機能拡張 | 「ドライバ拡張機能」の ⓘ → **Karabiner-DriverKit-VirtualHIDDevice をオン** → ターミナルで Enter |
| 手順 10-2 | プライバシーとセキュリティ → 入力監視 | **karabiner_grabber と Karabiner-Core-Service をオン**（2 つずつ並んでいたら全部）→ Enter |
| 手順 10-3 | プライバシーとセキュリティ → **システムとアプリの保護の上書き** | **Hammerspoon・AltTab・Rectangle をオン** → Enter |

- macOS 27 では、昔「アクセシビリティ」と呼ばれていた許可の画面は **「システムとアプリの保護の上書き」** という名前になっている。
  左の一覧にある「アクセシビリティ」は別物（見た目の設定）なので注意。
- 一覧に見当たらないときは、その画面の ＋ から `アプリケーション` の中のアプリを追加する。
  Karabiner の入力監視は `Karabiner-Elements.app/Contents/Helpers` の中にある。
- 許可を出したアプリは、一度終了して開き直すと確実に効く。
- 手順 10-1 で違う画面が開いたら、システム設定 → 一般 → ログイン項目と機能拡張 を自分で開く。

### 3. 確かめる

0. 一度ログアウトしてログインし直す（または再起動）。`defaults` で変えた設定の中には、すぐには効かないものがある。
1. 好きなアプリで Ctrl＋C / Ctrl＋V が効く。
2. 無変換で英字、変換で日本語になる。
3. 左 Win を単独で押すとアプリ一覧が開く。Win＋← でウィンドウが左半分になる。
4. Alt＋Tab でウィンドウが切り替わる。Dock のアイコンを右クリックすると「終了」「強制終了」が出る。
5. 最後にもう一度 `bash ~/Downloads/mac-windows-setup-main/setup.sh --dry-run` を打ち、手順 1〜8 がすべて「✓ 済み」になっていれば完了。

## スクリプトがやること（自動）

| 手順 | 中身 |
|---|---|
| 1 | Command Line Tools（`xcode-select --install`）。Xcode があればライセンス同意（`sudo xcodebuild -license accept`） |
| 2 | Homebrew を入れて `~/.zprofile` にパスを通す |
| 3 | `brew install --cask karabiner-elements hammerspoon alt-tab rectangle`（入っていないものだけ） |
| 4 | `~/llm/kill_front.sh`（Ctrl＋Alt＋F4 の強制終了）と `~/llm/dock_pin.py`（Dock への固定）を置く |
| 5 | `~/.config/karabiner/karabiner.json` を置く（キー割り当て一式。`__HOME__` を自分のホームに置き換える） |
| 6 | Hammerspoon の初期設定（メニューバー・Dock にアイコンを出さない、不具合報告を送らない）と `~/.hammerspoon/init.lua` |
| 7 | `defaults`: F キーを普通のファンクションキーに、ナチュラルスクロールは既定のオンのまま、スクリーンショットの保存先、macOS のタイル表示をオフ |
| 8 | `defaults`: Rectangle を Win＋矢印向けのショートカットに・どのキーでもショートカットにできる・ログイン時に起動・自動アップデート |
| 9 | 4 つのアプリを裏で起動（`open -g -a`） |
| 10 | 権限の画面を 1 つずつ開く（押すのは人） |

`--system` を付けると、Windows 風とは別のおすすめ設定も聞かれる（デスクトップ Mac 向け。ノートでは S3 を飛ばす）:
S1 ファイアウォールをオン / S2 macOS の自動インストールをオフ（FileVault がオンだと再起動後にログイン画面で止まるため）/ S3 停電後に自動起動・本体をスリープしない。

その他のオプション: `--yes`（全部聞かずに実行。人が押す画面は待たない）、`--help`。

## 注意

- **マウスのホイールの向き**は、Karabiner の機器ごとの設定（Logicool の USB Receiver、vendor 1133 / product 50475）で反転している。
  別のマウスなら Karabiner-EventViewer で `vendor_id` / `product_id` を調べて `files/karabiner/karabiner.json` の `devices` を直す。
  システム設定の「ナチュラルなスクロール」をオフにすると二重に反転するので、触らない。
- AltTab のログイン時の起動は AltTab 自身が設定する（`~/Library/LaunchAgents/com.lwouis.alt-tab-macos.plist`）。
  効いていなければ AltTab の設定画面で「ログイン時に起動」をオンにする。
- Hammerspoon のログイン時の起動は `init.lua` の `hs.autoLaunch(true)` で設定される。
- `dock_pin.py` は `/usr/bin/python3` で動くので、手順 1 の開発ツールが要る。

## 確認のテスト

- `tests/apply_test.sh`: 一時フォルダをホームに見立てて `setup.sh --yes` を 3 回走らせ、ファイルが正しく置かれること、
  2 回目は何も変わらずバックアップも増えないこと、書き換えたファイルだけが退避されて元に戻ることを確かめる
  （`brew`・`sudo`・`open`・`defaults` の書き込みはダミー）。
- `tests/dryrun_test.sh` は、`brew`・`sudo`・`open`・`defaults write` などを記録だけするダミーに差し替えて
`setup.sh --dry-run` を走らせ、何も呼ばれず何も変わらないことを確かめる（空のホームと実際のホームの両方）。

```bash
bash tests/apply_test.sh
```

```bash
bash tests/dryrun_test.sh
```
