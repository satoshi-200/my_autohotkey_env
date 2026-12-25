#Requires AutoHotkey v2.0
;==============================================================================
; config.ahk
; スクリプト全体の動作設定・共通の定数・キーコードの早見表
;==============================================================================

;--- 動作設定 -------------------------------------------------------------------
Persistent                                ; 常駐させる
#SingleInstance Force                     ; 再実行したら確認なしで入れ替える
#UseHook                                  ; RegisterHotkey を使わず、フックでホットキーを定義する（反応速度のため）
#HotIfTimeout 100                         ; 本体が応答しないときは、条件 1 つにつき 100ms で判定を打ち切る
ListLines False
KeyHistory 20                             ; 不具合の調査用にキー履歴を残す
ProcessSetPriority("High")
SendMode("Input")
CoordMode("Mouse", "Screen")
DllCall("SetThreadDpiAwarenessContext", "Ptr", -4, "Ptr")  ; Per-Monitor v2：座標を物理ピクセルで扱う

INPUT_MAX_MS := 120000                    ; 入力を奪うモードの上限。キーのリピートでも延長しない

; Windows は、反応の遅れたキーボードフックを黙って外す（外れるとホットキーが全部効かなくなる）。
; 入力が止まっているときに、定期的にフックを入れ直して自動で復旧させる。
SetTimer(Hook_Refresh, 30000)
Hook_Refresh() {
    if (A_TimeIdlePhysical < 3000)
        return
    for k in ["LShift", "RShift", "LCtrl", "RCtrl", "LAlt", "RAlt", "LWin", "RWin"]
        if GetKeyState(k, "P")
            return
    ; 離しを取りこぼすとフック自身の押下記録が更新されない。長い無操作の後は再設定を優先する。
    if (A_TimeIdlePhysical < 30000) {
        for k in ["vk1C", "vk1D", "vk20", "LButton", "RButton", "MButton"]
            if GetKeyState(k, "P")
                return
    }
    InstallKeybdHook(true, true)
    InstallMouseHook(true, true)
}

; 物理的には離れているのに、論理的に押されたままのキー（Alt+Tab 一覧の Alt など）を、起動時と終了時に離す。
; 異常終了や再読み込みで押しっぱなしが残り、クリックなどが効かなくなるのを防ぐ。
Mods_ReleaseStuck()
OnExit((*) => Mods_ReleaseStuck())
Mods_ReleaseStuck() {
    for k in ["LAlt", "RAlt", "LCtrl", "RCtrl", "LShift", "RShift", "LWin", "RWin"]
        if (GetKeyState(k) && !GetKeyState(k, "P"))
            Send("{Blind}{" k " up}")
}

;--- 共通の定数 -----------------------------------------------------------------
TOOLTIP_DURATION_MS := 1000               ; 完了・状態表示のツールチップを消すまでの時間
TOOLTIP_FONT_SIZE   := 9                  ; ツールチップの文字の大きさ（pt。Windows 標準は 9）
IME_TIP_MS          := 700                ; 変換・無変換で IME を切り替えたときの表示を消すまでの時間（0 で表示しない）

; ツールチップの番号（同時に出る表示が消し合わないように分ける。1 は入力待ちなどの一時表示）
TIP_ID_SHIFTHOLD := 18                    ; Shift 長押しモードの表示（出し続ける）
TIP_ID_CAPTURE   := 19                    ; 画面キャプチャの選択中の案内
TIP_ID_UI        := 20                    ; UI_Tip（完了の短い知らせ）

;--- キーコード早見表 -----------------------------------------------------------
; 修飾子：# Win　^ Ctrl　+ Shift　! Alt
; vk1C 変換　vk1D 無変換　vk20 Space　sc03A CapsLock　sc070 カタカナひらがな
; sc00F Tab　sc029 半角/全角　vk5Dsc15D アプリケーションキー（右クリックメニュー）
;
; テンキーのスキャンコード
;   NumpadEnter sc11C　NumpadAdd sc04E　NumpadSub sc04A　NumpadMult sc037　NumpadDiv sc135
;   Numpad0 sc052　Numpad1 sc04F　Numpad2 sc050　Numpad3 sc051　Numpad4 sc04B
;   Numpad5 sc04C　Numpad6 sc04D　Numpad7 sc047　Numpad8 sc048　Numpad9 sc049
;   NumpadDot / NumpadDel sc053（NumLock オフで切り替わる）　NumLock sc145　電卓 sc121
;   NumpadBackspace sc00E　NumpadEqual sc00C　NumpadTab sc00F　NumpadClear sc001（キーボードと共通）
