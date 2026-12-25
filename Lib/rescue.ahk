#Requires AutoHotkey v2.0
;==============================================================================
; rescue.ahk　非常口（Win+Insert）
;   クリックやキー入力が効かなくなったときに、PC を再起動せずに抜けるための別プロセス。
;   main.ahk が起動のたびに立ち上げる（もう動いていれば、すぐ終わる）。
;   フックを使わず RegisterHotKey で受けるので、main.ahk が固まっていても動く（Win+D が効く状態なら届く）。
;
;   Win+Insert を押すと、カーソルの位置に枠を出し、次の順に進む。どこかで枠をクリックできたら「直った」として止める。
;     0. 何も止めずに確かめる（その時点の状態を %TEMP%\ahk_recover.log に記録する）
;     1. main.ahk を強制終了する（その前にキー履歴を記録する）。カーソルの固定と、押されたままのキーも戻す
;     2. RESCUE_SUSPECTS の常駐ソフトを、上から 1 組ずつ止める
;   最後に、止めた main.ahk を起動し直す。止めた常駐ソフトは、次のサインインで戻る（Logi Options+ は updater が 1 分ほどで起動し直す）。
;   Shift・Ctrl・Alt が押されたままになっていても効くよう、それらを足した Win+Insert も受ける。
;==============================================================================
#SingleInstance Off
#NoTrayIcon

RESCUE_WAIT_MS := 8000                    ; 段階ごとに、枠のクリックを待つ時間
; main.ahk の次に止める常駐ソフト（上から 1 組ずつ。先頭は表示と記録に使う名前）
RESCUE_SUSPECTS := [
    ["Logi Options+", "logioptionsplus_agent.exe"],
    ["Lenovo TrackPoint キーボードのソフト", "HScrollFun.exe", "osd.exe", "MainCpl.exe", "SetSpeed.exe"]
]
SplitPath(A_ScriptDir, , &RESCUE_ROOT)    ; Lib の 1 つ上（main.ahk のあるフォルダ）
RESCUE_MAIN := RESCUE_ROOT "\main.ahk"
RESCUE_LOG_PATH := A_Temp "\ahk_recover.log"

; 管理者として止める役（Rescue_Kill が、権限が足りずに止められなかったものを渡す）
if (A_Args.Length && A_Args[1] = "kill") {
    for i, name in A_Args
        if (i > 1)
            Loop 5
                if !ProcessClose(name)
                    break
    ExitApp
}

; 1 つだけ動かす
Rescue_mutex := DllCall("CreateMutex", "Ptr", 0, "Int", 0, "Str", "Local\my_ahk_rescue", "Ptr")
if (A_LastError = 183)                    ; ERROR_ALREADY_EXISTS
    ExitApp

Persistent
ProcessSetPriority("High")
DetectHiddenWindows(true)
CoordMode("Mouse", "Screen")
Rescue_gui := "", Rescue_txt := "", Rescue_cnt := ""
Rescue_clicked := false, Rescue_busy := false
OnMessage(0x0312, Rescue_OnHotkey)        ; WM_HOTKEY
OnMessage(0x0201, Rescue_OnClick)         ; WM_LBUTTONDOWN
OnMessage(0x0204, Rescue_OnClick)         ; WM_RBUTTONDOWN
Rescue_Register()

Rescue_Register() {
    ok := 0
    for i, mods in [0, 4, 2, 1, 6, 5, 3, 7]   ; なし・Shift・Ctrl・Alt とその組み合わせ
        if DllCall("RegisterHotKey", "Ptr", A_ScriptHwnd, "Int", i, "UInt", 0x4008 | mods, "UInt", 0x2D)   ; MOD_NOREPEAT | MOD_WIN、VK_INSERT
            ok++
    Rescue_Log("待機開始 Win+Insert（登録 " ok "/8）")
    if !ok {
        ToolTip("非常口（Win+Insert）を登録できませんでした")
        SetTimer(ToolTip, -10000)
    }
}

Rescue_OnHotkey(*) {
    if !Rescue_busy
        SetTimer(Rescue_Run, -1)
    return 1
}

Rescue_Run() {
    global Rescue_busy := true
    try Rescue_Steps()
    catch Error as e
        Rescue_Log("エラー：" e.Message "（" e.What "、" e.Line " 行目）")
    Rescue_CloseBanner()
    Rescue_busy := false
}

Rescue_Steps() {
    Rescue_Log("==== Win+Insert ====`n" Rescue_State())
    Rescue_ShowBanner()
    Rescue_Log("合成クリック（枠へ）：" Rescue_Probe())
    fixed := "", stoppedMain := false, stoppedOthers := false
    if Rescue_WaitClick("まだ何も止めていません。") {
        fixed := "何も止めずに"
    } else {
        stoppedMain := Rescue_MainWindows().Length > 0
        Rescue_Log("main.ahk を止める：" Rescue_StopMain())
        if Rescue_WaitClick("AutoHotkey（main.ahk）を止めました。") {
            fixed := "AutoHotkey を止めたら"
        } else {
            for grp in RESCUE_SUSPECTS {
                Rescue_Log(grp[1] " を止める：" Rescue_Kill(grp))
                stoppedOthers := true
                if Rescue_WaitClick(grp[1] " を止めました。") {
                    fixed := grp[1] " を止めたら"
                    break
                }
            }
        }
    }
    if (fixed = "")
        Rescue_Log("止めたあとの状態：`n" Rescue_State())
    msg := (fixed != "") ? fixed "直りました。" : "直りませんでした。Ctrl+Alt+Del → サインアウトを試してください。`n応答なし：" Rescue_HungList()
    if stoppedMain {
        started := Rescue_StartMain()
        Rescue_Log("main.ahk を起動：" started)
        msg .= InStr(started, "失敗") ? "`nAutoHotkey を起動できませんでした。main.ahk を開いてください。" : "`nAutoHotkey を起動し直しました。"
    }
    if stoppedOthers
        msg .= "`n止めた常駐ソフトは、自動で戻るか、次のサインインで戻ります。"
    Rescue_Log("結果：" ((fixed != "") ? fixed "直った" : "直らない"))
    Rescue_Finish(msg "`n記録：%TEMP%\ahk_recover.log")
}

;------------------------------------------------------------------------------
; 枠（最前面にはしない。ほかの窓が上に被さってクリックを奪っているなら、ここも押せないようにするため）
;------------------------------------------------------------------------------
Rescue_ShowBanner() {
    global Rescue_gui, Rescue_txt, Rescue_cnt
    g := Gui("-Caption +Border +ToolWindow", "非常口")
    g.BackColor := "FFF2B3"
    g.MarginX := 16, g.MarginY := 12
    g.SetFont("s12 bold", "Meiryo UI")
    g.AddText("w480", "非常口（Win+Insert）")
    g.SetFont("s11 norm")
    Rescue_txt := g.AddText("w480 r6", "")
    Rescue_cnt := g.AddText("w480", "")
    g.Show("Hide AutoSize")
    WinGetPos(, , &w, &h, g)
    MouseGetPos(&mx, &my)
    x := mx - w // 2, y := my - h // 2
    Loop MonitorGetCount() {
        MonitorGetWorkArea(A_Index, &l, &t, &r, &b)
        if (mx >= l && mx < r && my >= t && my < b) {
            x := Max(l, Min(x, r - w)), y := Max(t, Min(y, b - h))
            break
        }
    }
    g.Show("x" x " y" y)
    Rescue_gui := g
}

Rescue_CloseBanner() {
    global Rescue_gui
    try Rescue_gui.Destroy()
    Rescue_gui := ""
}

; 枠を手前に出す（main.ahk のキー履歴の窓などに隠されたとき）
Rescue_Front() {
    DllCall("SetWindowPos", "Ptr", Rescue_gui.Hwnd, "Ptr", 0, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x43)   ; HWND_TOP、SWP_NOSIZE | SWP_NOMOVE | SWP_SHOWWINDOW
    DllCall("SetForegroundWindow", "Ptr", Rescue_gui.Hwnd)
}

Rescue_OnClick(wParam, lParam, msg, hwnd) {
    global Rescue_clicked
    if (IsObject(Rescue_gui) && DllCall("GetAncestor", "Ptr", hwnd, "UInt", 2, "Ptr") = Rescue_gui.Hwnd)   ; GA_ROOT
        Rescue_clicked := true
}

; 枠がクリックされるのを待つ。クリックされたら true
Rescue_WaitClick(state) {
    global Rescue_clicked := false
    Rescue_Front()
    Rescue_txt.Value := state "`nクリックが効くなら、この枠をクリックしてください。"
    end := A_TickCount + RESCUE_WAIT_MS
    while (A_TickCount < end && !Rescue_clicked) {
        Rescue_cnt.Value := "残り " Ceil((end - A_TickCount) / 1000) " 秒で次へ進みます"
        Sleep(100)
    }
    Rescue_Log(state " → " (Rescue_clicked ? "クリックあり" : "クリックなし"))
    return Rescue_clicked
}

Rescue_Finish(msg) {
    global Rescue_clicked := false
    Rescue_Front()
    Rescue_txt.Value := msg
    Rescue_cnt.Value := "（クリックで閉じます）"
    end := A_TickCount + 15000
    while (A_TickCount < end && !Rescue_clicked)
        Sleep(100)
}

; 枠の上で合成のクリックを送り、届くかを見る（フックやウィンドウの段階で止まっているかの手がかり。結果は記録だけ）
Rescue_Probe() {
    global Rescue_clicked := false
    under := Rescue_UnderCursor(&x, &y)
    if (under != Rescue_gui.Hwnd)
        return "送らない（カーソルの下：" Rescue_WinDesc(under) "）"
    off := A_PtrSize, size := (A_PtrSize = 8) ? 40 : 28   ; INPUT（type のあとに MOUSEINPUT）
    inp := Buffer(size * 2, 0)
    NumPut("UInt", 0x2, inp, off + 12)            ; INPUT_MOUSE、MOUSEEVENTF_LEFTDOWN
    NumPut("UInt", 0x4, inp, size + off + 12)     ; MOUSEEVENTF_LEFTUP
    sent := DllCall("SendInput", "UInt", 2, "Ptr", inp, "Int", size, "UInt")
    Loop 10 {
        Sleep(50)
        if Rescue_clicked
            break
    }
    r := (Rescue_clicked ? "届いた" : "届かない") "（送れた数 " sent "）"
    Rescue_clicked := false
    return r
}

;------------------------------------------------------------------------------
; 止める・起動する
;------------------------------------------------------------------------------
Rescue_MainWindows() {
    list := []
    for h in WinGetList("ahk_class AutoHotkey")
        try {
            if (InStr(WinGetTitle(h), RESCUE_MAIN " - AutoHotkey") = 1)
                list.Push(h)
        }
    return list
}

; main.ahk の「キー履歴」（最近のキーとクリック、フックの状態、押したままの起点キー）を、窓を開いて読む
Rescue_KeyHistory(h) {
    try {
        SendMessage(0x0111, 65409, 0, , h, , , , 2000)   ; WM_COMMAND、ID_VIEW_KEYHISTORY
        return ControlGetText("Edit1", h)
    } catch Error as e {
        return "（読めない：" e.Message "）"
    }
}

Rescue_StopMain() {
    out := ""
    for h in Rescue_MainWindows() {
        try {
            pid := WinGetPID(h)
            Rescue_Log("main.ahk のキー履歴（pid " pid "）：`n" Rescue_KeyHistory(h))
            ProcessClose(pid)
            out .= " pid " pid (ProcessWaitClose(pid, 2) ? " は残った" : " を止めた")
        }
    }
    DllCall("ClipCursor", "Ptr", 0)
    rel := ""
    for k in ["LButton", "RButton", "MButton", "LShift", "RShift", "LCtrl", "RCtrl", "LAlt", "RAlt", "LWin", "RWin"]
        if Rescue_IsDown(k) {
            Send("{Blind}" ((k ~= "Alt|Win") ? "{vkE8}" : "") "{" k " up}")   ; vkE8：Alt・Win だけ離したときのメニューやスタートを出さない
            rel .= " " k
        }
    return ((out = "") ? "動いていない" : Trim(out)) ((rel = "") ? "" : "、離したキー：" Trim(rel))
}

; 常駐ソフトを止める。権限が足りずに残ったものは、管理者としてもう一度止める
Rescue_Kill(grp) {
    out := "", left := ""
    for i, exe in grp {
        if (i = 1 || !ProcessExist(exe))
            continue
        Loop 5
            if !ProcessClose(exe)
                break
        if ProcessExist(exe)
            left .= " " exe
        else
            out .= " " exe
    }
    if (left != "") {
        try {
            Run('*RunAs "' A_AhkPath '" "' A_ScriptFullPath '" kill' left)
            Loop 20 {
                Sleep(250)
                alive := false
                for exe in StrSplit(Trim(left), " ")
                    alive := alive || ProcessExist(exe)
                if !alive
                    break
            }
        } catch Error as e {
            out .= " 管理者で実行できない（" e.Message "）"
        }
        for exe in StrSplit(Trim(left), " ")
            out .= " " exe (ProcessExist(exe) ? " は残った" : "（管理者で）")
    }
    return (out = "") ? "動いていない" : Trim(out)
}

Rescue_StartMain() {
    if Rescue_MainWindows().Length
        return "動いている"
    try {
        Run('"' A_AhkPath '" "' RESCUE_MAIN '"', RESCUE_ROOT, , &pid)
        return "pid " pid
    } catch Error as e {
        return "失敗（" e.Message "）"
    }
}

;------------------------------------------------------------------------------
; 記録
;------------------------------------------------------------------------------
Rescue_Log(text) {
    try {
        if (FileExist(RESCUE_LOG_PATH) && FileGetSize(RESCUE_LOG_PATH) >= 1048576)
            FileMove(RESCUE_LOG_PATH, RESCUE_LOG_PATH ".1", true)
        FileAppend(FormatTime(, "yyyy-MM-dd HH:mm:ss") " rescue " text "`n", RESCUE_LOG_PATH, "UTF-8")
    }
}

; その時点の入力の行き先と、押されたままのキー、応答のない窓、常駐ソフト
Rescue_State() {
    under := Rescue_UnderCursor(&x, &y)
    s := "  無操作 " A_TimeIdle " ms、カーソル " x "," y " の下：" Rescue_WinDesc(under)
    s .= "`n  前面：" Rescue_WinDesc(DllCall("GetForegroundWindow", "Ptr"))
    gti := Buffer((A_PtrSize = 8) ? 72 : 48, 0)    ; GUITHREADINFO
    NumPut("UInt", gti.Size, gti)
    if DllCall("GetGUIThreadInfo", "UInt", 0, "Ptr", gti) {
        s .= " flags=0x" Format("{:X}", NumGet(gti, 4, "UInt"))
        for i, name in ["focus", "capture", "menu", "movesize"] {
            h := NumGet(gti, 8 + i * A_PtrSize, "Ptr")
            if h
                s .= " " name "=" Rescue_WinDesc(h)
        }
    }
    rc := Buffer(16, 0)
    dpi := DllCall("SetThreadDpiAwarenessContext", "Ptr", -4, "Ptr")   ; GetClipCursor は物理ピクセルで返すので、画面の大きさも物理ピクセルで取って比べる
    if DllCall("GetClipCursor", "Ptr", rc) {
        l := NumGet(rc, 0, "Int"), t := NumGet(rc, 4, "Int"), r := NumGet(rc, 8, "Int"), b := NumGet(rc, 12, "Int")
        if (l != SysGet(76) || t != SysGet(77) || r - l != SysGet(78) || b - t != SysGet(79))
            s .= "`n  カーソルの移動範囲：" l "," t " - " r "," b
    }
    DllCall("SetThreadDpiAwarenessContext", "Ptr", dpi, "Ptr")
    down := ""
    for k in ["LButton", "RButton", "MButton", "LShift", "RShift", "LCtrl", "RCtrl", "LAlt", "RAlt", "LWin", "RWin", "vk1C", "vk1D", "vk20"]
        if Rescue_IsDown(k)
            down .= " " k
    s .= "`n  押されている（システムの状態）：" ((down = "") ? "なし" : Trim(down))
    s .= "`n  応答なし：" Rescue_HungList()
    procs := "main.ahk=" Rescue_MainWindows().Length
    for grp in RESCUE_SUSPECTS
        for i, exe in grp
            if (i > 1)
                procs .= " " exe "=" (ProcessExist(exe) ? 1 : 0)
    return s "`n  常駐：" procs
}

Rescue_UnderCursor(&x, &y) {
    pt := Buffer(8, 0)
    DllCall("GetCursorPos", "Ptr", pt)
    x := NumGet(pt, 0, "Int"), y := NumGet(pt, 4, "Int")
    return DllCall("GetAncestor", "Ptr", DllCall("WindowFromPoint", "Int64", NumGet(pt, 0, "Int64"), "Ptr"), "UInt", 2, "Ptr")
}

Rescue_IsDown(key) => DllCall("GetAsyncKeyState", "Int", GetKeyVK(key), "Short") < 0

Rescue_HungList() {
    out := ""
    for h in WinGetList()
        if (DllCall("IsWindowVisible", "Ptr", h) && DllCall("IsHungAppWindow", "Ptr", h))
            out .= " " Rescue_WinDesc(h)
    return (out = "") ? "なし" : Trim(out)
}

Rescue_WinDesc(h) {
    if !h
        return "なし"
    exe := cls := "?", ex := 0
    try exe := WinGetProcessName(h)
    try cls := WinGetClass(h)
    try ex := WinGetExStyle(h)
    return exe "[" cls "]" ((ex & 0x8) ? " 最前面" : "") ((ex & 0x20) ? " 透過" : "") (DllCall("IsHungAppWindow", "Ptr", h) ? " 応答なし" : "")
}
