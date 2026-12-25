# 依頼メモ

今後やりたい改善・機能追加と、これまでの依頼の一覧。番号は付け直さない（欠番はそのまま）。
状態：着手中 / 済 / 保留。着手したら「着手中」、終わったら「済」にする。
方針は `principles.md`、未実装のアイデアは `ideas.md`。

**このファイルは短く保つ。** 検討メモ・確かめたこと・経緯は、終わった依頼ごとに `archive/backlog_history.md`（当時の全文。#番号で探す）へ移す。
ここには 1 行の要約だけ残す。現在の割り当て・仕様は、`keymap\` と、画面（クイックメニュー A → K）を見る（メモの内容は、その後の割り当て変更で古くなっていることがある）。

## 進行中・要望待ち

| # | 状態 | 内容 |
| :--- | :--- | :--- |
| 5 | 着手中 | PowerPoint / Office の詰め合わせ（`Lib/powerpoint_pack.ahk`、`Lib/office_common.ahk`）。土台はできた。要望を聞いて機能を足す。クイックメニューの O |
| 22 | 保留 | Keychron Orca Echo（左右分割・少キー・Fn1 レイヤー）への乗り換え。実機待ち。方針：本体のキー割り当てで、他のキーボードと同じキーコード（変換・無変換・Caps 相当を含む）を出すようにし、AHK は共通のまま使う。AHK 無効時は本体の割り当てだけで使える。最優先：fn1 → 無変換、右のトラックボール横の矢印 → 変換、fn1 の右隣の印字なしキー（ノブ側の大きいキー）→ Space（今の AHK を十分に動かす）。Tab の位置 → Caps（Tab は別の場所へ）。AHK 無効時は、本体の「従来の割り当て」の層を、使用頻度の低い端のキー（エンコーダー押し込みなど）で切り替える案。今どちらの層かは、本体のライト・LED の層別表示を第一候補、AHK 側の通知（切り替えキーが送る未使用キーコードを拾う）を第二候補として、実機で確かめる。確認：US 刻印と Windows の JIS 設定の記号ずれ、接続切り替えの置き場所 |

## 済（要約。詳細は `archive/backlog_history.md`）

| # | 内容 | 主な場所 |
| :--- | :--- | :--- |
| 1 | フォーカス中の部品をクリックで画面キャプチャ（のち、割り付けを外して archive へ） | `Lib/screen_capture.ahk` |
| 2 | Vimium C 風ヒントの暗転をなくす | `Lib/vimium_c_hints.ahk` |
| 3 | JIS 配列の図でキー割り当てを見える化 | `Lib/keymap_view.ahk` / `.html` |
| 4 | 日付入力（日付 → フォーマットの 2 段階） | `Lib/date_input.ahk` |
| 6 | Shift 長押しモード（Caps → 無変換。Enter は IME が半角英数なら、まずモードを抜けるだけ。上端の帯でモード中を表示） | `Lib/shift_hold.ahk` |
| 7 | リファクタリング（部品の分割、未使用コードの archive、名前の統一） | 全体 |
| 8 | カーソル移動モード（キーボード配置のグリッドジャンプ） | `Lib/mouse_grid.ahk` |
| 9 | Vimium C 風ヒントを、Space+A で左手だけで入力 | `Lib/vimium_c_hints.ahk` |
| 10 | InputHook モードの共通の骨組み | `Lib/key_mode.ahk` |
| 11 | モードの案内が押したい場所を隠さない（左下に短く） | `Lib/key_mode.ahk` |
| 12 | ウィンドウ・タブ・モニター切り替えの決定キーをそろえる（g / h / v / b / n / Enter） | `Lib/window_switch.ahk` |
| 13 | キー割り当て画面で設定値も編集 | `Lib/settings_view.ahk` |
| 14 | 図形編集モードを Office 共通に（Word・Excel でも） | `Lib/office_common.ahk` |
| 15 | 無変換 + かな：縦に並んだモニターへ | `Lib/mouse_cursor.ahk` |
| 16 | 変換・無変換・Space の短押し（IME 切り替え・空白。Shift+Space / Ctrl+Space も通す） | `keymap/hold_keys.ahk` 末尾 |
| 17 | 変換と無変換を両方押したままの 3 キー割り当て | `keymap/chord_keys.ahk` |
| 18 | Caps → 変換 / Space の入れ替え。短押し・3 キーを一覧に出す。特殊キーの割り当て解除の不具合を直す | `keymap/leader_keys.ahk`、`Lib/keymap_view.*` |
| 19 | 押す順番を区別する 3 キー（無変換 → 変換 は `chord_ordered_keys.ahk`）。割り当てのないキーは何も起きない | `Lib/chord.ahk` |
| 20 | Space + m / , / . / / にクリック類（Ctrl+クリック・ダブル・右・中） | `keymap/hold_keys.ahk` |
| 21 | 付箋スクリーンショット（撮った範囲を最前面に固定。クリックで拡大、ドラッグで移動、右クリックで 1 枚、Caps → t の X で全部消す） | `Lib/capture_pin.ahk` |
| 23 | 入力が戻らなくなる経路の対策（フック再設定、押下・カーソル固定の解除、入力待ちと撮影の時間制限）。クリック不能の原因は未確定 | `Lib/config.ahk`、`Lib/key_wait.ahk`、`Lib/key_mode.ahk`、`Lib/mouse_cursor.ahk`、`Lib/screen_capture.ahk` |
| 24 | 非常口 Win+Insert（別プロセス。記録 → AHK → Logi Options+ → Lenovo の順に止め、枠をクリックできるかで確かめて、AHK を起動し直す）。クリック不能の原因は未確定 | `Lib/rescue.ahk`、`main.ahk` |

## 書き方
- 依頼が来たら、表に 1 行足して「着手中」にする。
- 終わったら「済」にして、詳細（検討・確かめたこと・注意）は `archive/backlog_history.md` の末尾に `### N. 題` として追記し、ここは要約 1 行にする。
- 実機で確かめることが残っているものは、`archive/backlog_history.md` の該当の節に書く。
