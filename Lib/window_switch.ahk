#Requires AutoHotkey v2.0
;==============================================================================
; window_switch.ahk
; キーを押すたびにその場で切り替え、ほかのキーで決定するモード
;   ・アプリ切り替え（Alt+Tab の一覧を出したまま選ぶ。Caps → e）
;   ・タブ・ページの連続切り替え（Caps → d）（KeyCycler）
;   ・ウィンドウを別のモニターへ移す・大きさを変える（Caps → r）
; 共通の部品（IH_HotkeyTrigger / IH_ChoiceHook / IH_IsCancelKey）は key_wait.ahk にある
;==============================================================================
#Include %A_LineFile%\..\config.ahk
#Include %A_LineFile%\..\key_wait.ahk
#Include %A_LineFile%\..\ui_common.ahk

; タブ・ページ切り替え、モニター移動で決定するキー（ほかのキーは無視する）
;   キャプチャの選択の G / H、Space+g / h（Enter）・Space+b / n（クリック）に合わせる。v は b より近いので加える
SWITCH_DECIDE_KEYS := ["g", "h", "v", "b", "n", "Enter", "NumpadEnter"]
SWITCH_DECIDE_HINT := "g / h / v / b / n / Enter：決定　Esc / Caps / Space+Caps：元に戻す"

_Switch_IsDecideKey(key) {
    for k in SWITCH_DECIDE_KEYS
        if (key = k)
            return true
    return false
}

; Space が来たとき：押したまま打ったキーが決定・取り消しならそのキー、それ以外（Space だけを含む）は ""（無視）
_Switch_SpaceChord() {
    key := IH_KeyWhileSpaceHeld()
    return (_Switch_IsDecideKey(key) || IH_IsCapsKey(key)) ? key : ""
}

;------------------------------------------------------------------------------
; アプリ切り替え
;   Alt を押したままの状態を代わりに作り、Alt+Tab の一覧を出したまま選ばせる。
;   AppSwitcher_Show(reverse, pairKey)
;     reverse … false：次のアプリから、true：前（一覧の最後）のアプリから
;     pairKey … 逆方向に動かすキー（省略可）
;   呼び出しに使ったキーは自動で調べ、そのキーで同じ方向へ続けて動かせる。
;     例：Caps → e で AppSwitcher_Show(false, "w") … e：次、w：前
;   j k l ; / a s d f：一覧の中で ← / ↑ / ↓ / → に動かす
;   Space を押したまま：g / h＝決定、Caps＝キャンセル（Space だけなら無視）。矢印は下の「矢印」を参照
;   矢印：j k l ; / a s d f と普通の矢印キーのほか、keymap\hold_keys.ahk で Space・無変換に割り当てた矢印（ホイール含む）も同じに使える
;   変換や v など他のキー：決定　Delete / x / c：選択中のウィンドウを閉じる　Esc / Caps / :：キャンセル
;   APPSWITCH_IDLE_SEC 秒操作がなければ、そのとき選んでいるアプリに決定する。
;   決定後はマウスカーソルをそのウィンドウの中央へ移し、Ctrl を押して位置を表示する
;   （Windows の「Ctrl キーを押すとポインターの位置を表示する」をオンにしておくこと）。
;------------------------------------------------------------------------------
APPSWITCH_IDLE_SEC := 3
APPSWITCH_ARROWS := Map(
    "j", "Left", "k", "Up", "l", "Down", ";", "Right",
    "a", "Left", "s", "Up", "d", "Down", "f", "Right")
APPSWITCH_CLOSE_KEYS := ["Delete", "x", "c"]   ; 選択中のウィンドウを閉じるキー
APPSWITCH_PLAIN_ARROWS := ["Left", "Up", "Down", "Right"]   ; 普通の矢印キー

; Space・無変換を押したまま打つ矢印（keymap\hold_keys.ahk の「SendInput("{Left}")」「Text_WheelCursor("Up")」などの割り当て）を、
; モード中だけ有効なホットキーとして登録する。割り当てを変えれば、モードもこれに従う（再読み込み後）。
; Space は InputHook に届かないことがあり、ホイールは InputHook に届かないので、ホットキーで受ける。
AppSwitch_hook := ""
AppSwitch_moved := false

_AppSwitcher_Active(*) => IsObject(AppSwitch_hook)

_AppSwitcher_HotArrow(dir) {
    global AppSwitch_moved := true
    Send("{Blind}{" dir "}")
    try AppSwitch_hook.Stop()                       ; 待ち時間を数え直す（Stopped はループ側で読み飛ばす）
}

_AppSwitcher_RegisterArrows() {
    try
        src := KP_Read("hold_keys.ahk")
    catch
        return
    HotIf(_AppSwitcher_Active)
    for prefix in ["vk20", "vk1D"]
        for row in KP_HoldRows(src, prefix) {
            if !RegExMatch(row.action, "^(?:SendInput\(`"(?:\{Blind\})?\{(Left|Up|Down|Right)\}`"\)|Text_WheelCursor\(`"(Left|Up|Down|Right)`"\))$", &m)
                continue
            dir := m[1] != "" ? m[1] : m[2]
            try Hotkey(prefix " & " row.key, ((d, *) => _AppSwitcher_HotArrow(d)).Bind(dir))
        }
    HotIf()
}
_AppSwitcher_RegisterArrows()

AppSwitcher_Show(reverse := false, pairKey := "") {
    global AppSwitch_hook, AppSwitch_moved
    AppSwitch_moved := false
    startHwnd := WinExist("A")
    try {
        result := IH_RunMode(_AppSwitcher_Select, reverse, pairKey, &steps, &posUnknown)
    } finally {
        if IsObject(AppSwitch_hook) {
            h := AppSwitch_hook
            AppSwitch_hook := ""
            try h.Stop()
            finally Send("{Alt up}")
        }
    }
    if (result = "決定") {
        ; 切り替わったウィンドウの中央へカーソルを移し、Ctrl で位置を知らせる波紋を出す
        _AppSwitcher_MoveCursorToCenter(_AppSwitcher_WaitTarget(startHwnd, steps != 0 || posUnknown || AppSwitch_moved))
        Send("{LCtrl}")
    }
    UI_TipFlash((result = "決定" ? "✅" : "❌") " [アプリ切り替え] " result)
}

_AppSwitcher_Select(reverse, pairKey, &steps, &posUnknown) {
    global AppSwitch_hook
    triggerKey := IH_HotkeyTrigger(&prefix, IH_hook.Input)
    sameVK := (triggerKey != "") ? GetKeyVK(triggerKey) : 0
    pairVK := (pairKey != "") ? GetKeyVK(pairKey) : 0
    h := IH_ChoiceHook(APPSWITCH_IDLE_SEC, prefix)

    nextName := reverse ? pairKey : triggerKey
    prevName := reverse ? triggerKey : pairKey
    hint := (nextName != "" ? nextName "：次　" : "") (prevName != "" ? prevName "：前　" : "")
    closeHint := ""
    for k in APPSWITCH_CLOSE_KEYS
        closeHint .= (closeHint = "" ? "" : " / ") k

    AppSwitch_hook := h
    Send("{Alt down}" (reverse ? "+{Tab}" : "{Tab}"))
    steps := reverse ? -1 : 1                       ; 一覧で動かした量（0 なら元のウィンドウに戻る）
    posUnknown := false                             ; 矢印で動かす・閉じると、steps では判断できなくなる
    result := "決定"
    guard := IH_LoopGuard()
    loop {
        guard.Begin()
        UI_ToolTip("🔀 [アプリ切り替え] " hint "j k l `; / a s d f / 矢印キー：←↑↓→`n変換 / Enter など：決定　" closeHint "：閉じる　Esc / Caps / :：キャンセル"
            . "`nSpace・無変換 + 矢印の割り当て（ホイール含む）：←↑↓→"
            . "`nSpace+g / h：決定　Space+Caps：キャンセル"
            . "`n（" APPSWITCH_IDLE_SEC " 秒操作しなければ決定）")
        h.Start()                                   ; 待ち時間は押すたびに数え直す
        h.Wait()
        if guard.Tripped() {
            Send("{Blind}{Esc}")
            result := "キャンセル"
            break
        }
        if (h.EndReason = "Stopped")                ; Space・無変換+矢印のホットキーが矢印を送った
            continue
        key := h.EndKey
        vk := (h.EndReason = "EndKey") ? GetKeyVK(key) : 0
        if (vk = 0x20) {                            ; Space：押したまま打ったキーで決める（Space だけなら何もしない）
            key := IH_KeyWhileSpaceHeld()
            if (key = "")
                continue
            if (key = "Escape" || IH_IsCapsKey(key)) {
                Send("{Blind}{Esc}")
                result := "キャンセル"
                break
            }
            else if _Switch_IsDecideKey(key)
                break
            continue
        }
        if (vk && vk = sameVK) {
            Send(reverse ? "{Blind}+{Tab}" : "{Blind}{Tab}")
            steps += reverse ? -1 : 1
        }
        else if (vk && vk = pairVK) {
            Send(reverse ? "{Blind}{Tab}" : "{Blind}+{Tab}")
            steps += reverse ? 1 : -1
        }
        else if APPSWITCH_ARROWS.Has(key) || _AppSwitcher_IsPlainArrow(key) {
            Send("{Blind}{" (APPSWITCH_ARROWS.Has(key) ? APPSWITCH_ARROWS[key] : key) "}")
            posUnknown := true
        }
        else if _AppSwitcher_IsCloseKey(key) {      ; Alt+Tab 標準の「選んでいるウィンドウを閉じる」
            Send("{Blind}{Delete}")
            posUnknown := true
        }
        else {
            if (key = "Escape" || IH_IsCapsKey(key)  ; Esc / Caps / :（JIS）
                || (vk && DllCall("MapVirtualKey", "UInt", vk, "UInt", 2, "UInt") = Ord(":"))) {
                Send("{Blind}{Esc}")
                result := "キャンセル"
            }
            break
        }
    }
    return result
}

_AppSwitcher_IsPlainArrow(key) {
    for k in APPSWITCH_PLAIN_ARROWS
        if (key = k)
            return true
    return false
}

_AppSwitcher_IsCloseKey(key) {
    for k in APPSWITCH_CLOSE_KEYS
        if (key = k)
            return true
    return false
}

; 切り替え先のウィンドウが前面に来るのを待つ（Alt+Tab の一覧画面自体は除く）
; expectOther = true なら、元と違うウィンドウに替わるまで timeoutMs まで待つ
_AppSwitcher_WaitTarget(startHwnd, expectOther := true, timeoutMs := 1500, sameWinMs := 200) {
    t0 := A_TickCount
    last := 0
    loop {
        hwnd := DllCall("GetForegroundWindow", "Ptr")
        if (hwnd && !_AppSwitcher_IsSwitcherUI(hwnd)) {
            last := hwnd
            if (hwnd != startHwnd)
                return hwnd
            if (!expectOther && A_TickCount - t0 >= sameWinMs)
                return hwnd
        }
        if (A_TickCount - t0 >= timeoutMs)
            return last                             ; 一覧画面そのものは返さない
        Sleep(1)                                    ; タイマー分解能は mouse_cursor.ahk で 1ms にしてある
    }
}

_AppSwitcher_IsSwitcherUI(hwnd) {
    try cls := WinGetClass(hwnd)
    catch
        return true
    return cls = "XamlExplorerHostIslandWindow" || cls = "MultitaskingViewFrame"
        || cls = "TaskSwitcherWnd" || cls = "ForegroundStaging"
}

; ウィンドウの見えている範囲（影を除く）の中央へカーソルを移す
_AppSwitcher_MoveCursorToCenter(hwnd) {
    if (!hwnd || !WinExist(hwnd))
        return
    t0 := A_TickCount
    while (WinGetMinMax(hwnd) = -1) {               ; 最小化から復元中は位置が確定しないので待つ
        if (A_TickCount - t0 >= 1000)
            return
        Sleep(10)
    }
    rc := UI_VisibleRect(hwnd)
    DllCall("SetCursorPos", "Int", (rc.l + rc.r) // 2, "Int", (rc.t + rc.b) // 2)
}

;------------------------------------------------------------------------------
; KeyCycler：キーを押すたびにその場で操作するモード
;   actions … キー → [送るキー, 表示名]
;   SWITCH_DECIDE_KEYS（g / h / v / b / n / Enter。Space を押したままでも同じ）・Esc / Caps / Space+Caps：そこで終える（戻さない）
;   ほかのキーは無視。KEYCYCLE_IDLE_SEC 秒操作がなければ決定する。
;------------------------------------------------------------------------------
KEYCYCLE_IDLE_SEC := 3

KeyCycler_Show(title, actions) => UI_TipFlash(IH_RunMode(_KeyCycler_Run, title, actions))

_KeyCycler_Run(title, actions) {
    h := IH_ChoiceHook(KEYCYCLE_IDLE_SEC)

    ; 同じ動作のキーはまとめて表示する（例：次のタブ：f j）
    keysOf := Map(), order := []
    for k, a in actions {
        if !keysOf.Has(a[2])
            keysOf[a[2]] := "", order.Push(a[2])
        keysOf[a[2]] .= " " k
    }
    hint := ""
    for label in order
        hint .= label "：" Trim(keysOf[label]) "　"

    guard := IH_LoopGuard()
    loop {
        guard.Begin()
        UI_ToolTip("📑 [" title "] " hint "`ng / h / v / b / n / Enter / Esc / Caps / Space+Caps：決定"
            . "`n（" KEYCYCLE_IDLE_SEC " 秒操作しなければ決定）")
        h.Start()                                   ; 待ち時間は押すたびに数え直す
        h.Wait()
        if guard.Tripped()
            break
        if (h.EndReason = "Timeout")
            break
        key := StrLower(h.EndKey)
        if (GetKeyVK(key) = 0x20)                   ; Space：押したまま打ったキーで決める（Space だけなら何もしない）
            key := StrLower(_Switch_SpaceChord())
        if actions.Has(key)
            SendInput(actions[key][1])
        else if (_Switch_IsDecideKey(key) || key = "Escape" || IH_IsCapsKey(key))
            break
    }
    return "✅ [" title "] 決定"
}

;--- タブ・ページの連続切り替え（Caps → d）-------------------------------------
; 右手は左＝前・右＝次の向き
TABPAGE_ACTIONS := Map(
    "f", ["^{Tab}", "次のタブ"],
    "a", ["^+{Tab}", "前のタブ"],
    "d", ["^{PgDn}", "次のページ"],
    "s", ["^{PgUp}", "前のページ"],
    "w", ["^{w}", "タブを閉じる"],
    "e", ["^{t}", "新しいタブ"],
    "t", ["^+{PgDn}", "タブを右へ移動"],
    "tab", ["^+{PgUp}", "タブを左へ移動"],
    "r", ["^+{t}", "閉じたタブを復元"],
    "j", ["^+{Tab}", "前のタブ"],
    ";", ["^{Tab}", "次のタブ"],
    "k", ["^{PgUp}", "前のページ"],
    "l", ["^{PgDn}", "次のページ"],
    "i", ["^{PgUp}", "前のページ"],
    "o", ["^{PgDn}", "次のページ"])

TabPageSwitcher_Show() => KeyCycler_Show("タブ・ページ切り替え", TABPAGE_ACTIONS)

;------------------------------------------------------------------------------
; ウィンドウを別のモニターへ移す（Caps → r）
;   Win+Shift+→ / ← でアクティブウィンドウを移し、カーソルをそのウィンドウの中央へ動かして、そのウィンドウをアクティブにする。
;   WindowMonitor_Show(reverse)
;     reverse … false：次のモニターへ、true：前のモニターへ
;   呼び出した直後は動かさない。呼び出しに使ったキー（Caps → Tab なら Tab）をもう一度押すと次へ、Shift 付きで前へ。
;   w：Win+↑、e：Win+↓ で大きさを変える。
;   SWITCH_DECIDE_KEYS（g / h / v / b / n / Enter。Space を押したままでも同じ）・Esc / Caps / Space+Caps：そのときのモニターで決定
;   ほかのキー（Space だけを含む）は無視する。WINMONITOR_IDLE_SEC 秒操作がなければ、そのときのモニターで決定する。
;------------------------------------------------------------------------------
WINMONITOR_IDLE_SEC := 3

WindowMonitor_Show(reverse := false) => UI_TipFlash(IH_RunMode(_WinMonitor_Run, reverse))

_WinMonitor_Run(reverse) {
    count := MonitorGetCount()
    hwnd := WinExist("A")
    if !hwnd
        return "🖥 [モニター移動] 対象のウィンドウがありません"

    triggerKey := IH_HotkeyTrigger(&prefix, (IH_hook.EndKey != "") ? IH_hook.EndKey : IH_hook.Input)
    sameVK := (triggerKey != "") ? GetKeyVK(triggerKey) : 0
    h := IH_ChoiceHook(WINMONITOR_IDLE_SEC, prefix)

    mon := _WinMonitor_Info(hwnd)                   ; 呼び出した時点では動かさない（キーを押したときに移す）
    moved := false
    guard := IH_LoopGuard()
    loop {
        guard.Begin()
        UI_ToolTip("🖥 [モニター移動] モニター " mon.idx " / " count
            . "`n" triggerKey "：次　Shift+" triggerKey "：前　w：大きく（Win+↑）　e：小さく（Win+↓）"
            . "`ng / h / v / b / n / Enter / Esc / Caps / Space+Caps：決定"
            . "`n（" WINMONITOR_IDLE_SEC " 秒操作しなければ決定）")
        h.Start()                                   ; 待ち時間は押すたびに数え直す
        h.Wait()
        if (h.EndReason = "Timeout" || guard.Tripped())
            break
        key := h.EndKey
        vk := (h.EndReason = "EndKey") ? GetKeyVK(key) : 0
        if (vk = 0x20)                              ; Space：押したまま打ったキーで決める（Space だけなら何もしない）
            key := _Switch_SpaceChord(), vk := (key != "") ? GetKeyVK(key) : 0
        if (vk && vk = sameVK) {
            if (count > 1) {
                back := (reverse != GetKeyState("Shift"))   ; Shift 付きなら逆方向
                mon := _WinMonitor_Step(hwnd, back)
                moved := true
            }
        }
        else if (key = "w" || key = "e") {
            if (WinGetMinMax(hwnd) = -1) {          ; 最小化中は Win+↑ が効かないので元に戻すだけ
                if (key = "w")
                    WinRestore(hwnd), WinActivate(hwnd)
            }
            else {
                try WinActivate(hwnd)
                Send(key = "w" ? "#{Up}" : "#{Down}")
            }
        }
        else if (_Switch_IsDecideKey(key) || key = "Escape" || IH_IsCapsKey(key))
            break                                   ; Esc / Caps も取り消しではなく、そのときのモニターで決定する
    }
    if moved                                        ; 大きさを変えた後の中央へ合わせ直す
        _WinMonitor_Focus(hwnd)
    return "✅ [モニター移動] 決定"
}

; ウィンドウを隣のモニターへ移し、カーソルをそのモニターの中央へ動かす
_WinMonitor_Step(hwnd, back) {
    before := DllCall("MonitorFromWindow", "Ptr", hwnd, "UInt", 2, "Ptr")
    try WinActivate(hwnd)
    Send(back ? "#+{Left}" : "#+{Right}")
    deadline := A_TickCount + 500
    while (DllCall("MonitorFromWindow", "Ptr", hwnd, "UInt", 2, "Ptr") = before && A_TickCount < deadline)
        Sleep(15)
    _WinMonitor_Focus(hwnd)
    return _WinMonitor_Info(hwnd)
}

; ウィンドウをアクティブにし、カーソルをその中央へ動かす
_WinMonitor_Focus(hwnd) {
    try WinActivate(hwnd)
    if (WinGetMinMax(hwnd) = -1)
        return
    WinGetPos(&x, &y, &w, &h, hwnd)
    DllCall("SetCursorPos", "Int", x + w // 2, "Int", y + h // 2)
}

; ウィンドウがいるモニターの番号と中央の座標
_WinMonitor_Info(hwnd) {
    r := UI_MonitorRectFromWindow(hwnd)
    cx := (r.L + r.R) // 2, cy := (r.T + r.B) // 2
    return {idx: UI_MonitorFromPoint(cx, cy), cx: cx, cy: cy}
}
