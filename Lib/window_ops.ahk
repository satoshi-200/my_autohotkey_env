#Requires AutoHotkey v2.0
;==============================================================================
; window_ops.ahk
; ウィンドウ・仮想デスクトップ・システムの操作（クイックメニューの W / D / S / A / V から呼ぶ）
;   quick_menu.ahk から分けた。関数名の QM_ はそのまま
;   Window_CloseAndFocus（Space+F → [ / ]）もここにある
;==============================================================================
#Include %A_LineFile%\..\ui_common.ahk
#Include %A_LineFile%\..\mouse_cursor.ahk

BACKUP_KEEP := 10                                  ; Box に残すバックアップの数（超えたら古いものから消す。0 で消さない）
QM_BACKUP_JOB := ""

;--- ウィンドウ ---------------------------------------------------------------
QM_ToggleTopmost() {
    WinSetAlwaysOnTop(-1, "A")
    UI_Tip((WinGetExStyle("A") & 0x8) ? "常に最前面：ON" : "常に最前面：OFF")
}

QM_ToggleTransparent() {
    cur := WinGetTransparent("A")
    WinSetTransparent((cur = "") ? 200 : "Off", "A")
    UI_Tip((cur = "") ? "半透明：ON" : "半透明：OFF")
}

QM_CenterWindow() {
    if !(hwnd := WinExist("A"))
        return
    if (WinGetMinMax(hwnd) = 1)
        WinRestore(hwnd)
    WinGetPos(&x, &y, &w, &h, hwnd)
    MonitorGetWorkArea(UI_MonitorFromPoint(x + w // 2, y + h // 2), &l, &t, &r, &b)
    WinMove(l + (r - l - w) // 2, t + (b - t - h) // 2, , , hwnd)
}

QM_CopyWindowInfo() {
    if !WinExist("A")
        return
    text := Format("Title: {}`r`nClass: ahk_class {}`r`nExe:   ahk_exe {}`r`nPath:  {}"
        , WinGetTitle("A"), WinGetClass("A"), WinGetProcessName("A"), WinGetProcessPath("A"))
    A_Clipboard := text
    UI_Tip("ウィンドウ情報をコピーしました`n`n" text, 3000)
}

;--- システム・アプリ ---------------------------------------------------------
QM_ShowClipboard() {
    t := A_Clipboard
    MsgBox((t = "") ? "（文字なし）" : SubStr(t, 1, 2000) (StrLen(t) > 2000 ? "`n…（以下省略）" : "")
        , "クリップボードの内容")
}

QM_DisplayOff() {
    Sleep(500)                                                   ; キーを離した信号で再点灯しないよう待つ
    DllCall("PostMessage", "Ptr", 0xFFFF, "UInt", 0x0112, "Ptr", 0xF170, "Ptr", 2)  ; SC_MONITORPOWER
}

QM_OpenScriptInCode() {
    try Run('code "' A_ScriptDir '"', , "Hide")
    catch
        Run(A_ScriptDir)
}

QM_ExitScript() {
    if (MsgBox("実行中のスクリプトを終了しますか？", "AutoHotkey", "OKCancel Icon? Default2") = "OK")
        ExitApp()
}

QM_CompileScript() {
    title := "コンパイルの実行"
    if A_IsCompiled {
        MsgBox("コンパイルするには、main.ahk を AutoHotkey で起動してください。", title, "Icon!")
        return
    }

    SplitPath(A_AhkPath, , &ahkDir)
    compiler := ""
    for path in [ahkDir "\..\Compiler\Ahk2Exe.exe", ahkDir "\Compiler\Ahk2Exe.exe"
        , A_ProgramFiles "\AutoHotkey\Compiler\Ahk2Exe.exe"] {
        if FileExist(path) {
            compiler := path
            break
        }
    }
    if (compiler = "") {
        MsgBox("Ahk2Exe が見つかりません。AutoHotkey Dash の「Compile」からインストールしてください。", title, "Icon!")
        return
    }

    output := A_ScriptDir "\main.exe"
    if FileExist(output) && (MsgBox("次のファイルを上書きしますか？`n" output, title, "OKCancel Icon? Default2") != "OK")
        return

    cmd := Format('"{1}" /in "{2}" /out "{3}" /base "{4}" /cp 65001 /compress 0'
        , compiler, A_ScriptFullPath, output, A_AhkPath)
    try code := RunWait(cmd, A_ScriptDir)
    catch as e {
        MsgBox("Ahk2Exe を起動できませんでした。`n" e.Message, title, "Icon!")
        return
    }
    if (code != 0 || !FileExist(output)) {
        detail := (code != 0) ? "終了コード: " code : "出力ファイルが見つかりません。"
        MsgBox("コンパイルに失敗しました。`n" detail, title, "Icon!")
        return
    }
    UI_Tip("コンパイルしました`n" output, 3000)
}

; 個人のパスを書かないよう、利用者のフォルダと利用者名から組み立てる
QM_BackupRoot() => EnvGet("USERPROFILE") "\Box\" A_UserName "\20_開発・効率化\autohotkey\backup"
QM_BackupLocalDir() => EnvGet("USERPROFILE") "\Desktop\my_autohotkey_env-main"

; Box 同期フォルダへのバックアップを別プロセスで開始する（コピー中も AHK を使える）
QM_BackupScript() {
    global QM_BACKUP_JOB, BACKUP_KEEP
    if IsObject(QM_BACKUP_JOB) {
        UI_Tip("バックアップはすでに実行中です")
        return
    }

    root := QM_BackupRoot()
    if !DirExist(root) {
        MsgBox("バックアップ先が見つかりません。`n" root, "バックアップ", "Icon!")
        return
    }
    stamp := A_Now
    loop {
        dest := root "\autohotkey_" FormatTime(stamp, "yyyyMMdd_HHmmss")
        if !DirExist(dest)
            break
        stamp := DateAdd(stamp, 1, "Seconds")
    }
    worker := A_ScriptDir "\Lib\backup_worker.ps1"
    if !FileExist(worker) {
        MsgBox("バックアップ処理のファイルが見つかりません。`n" worker, "バックアップ", "Icon!")
        return
    }
    resultFile := A_Temp "\ahk_backup_" DllCall("GetCurrentProcessId", "UInt") "_" A_TickCount ".result"
    command := Format('powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{1}" -SourcePath "{2}" -Destination "{3}" -BackupRoot "{4}" -Keep {5} -ResultFile "{6}"'
        , worker, A_ScriptDir, dest, root, BACKUP_KEEP, resultFile)
    QM_BACKUP_JOB := {starting: true}
    try {
        Run(command, A_ScriptDir, "Hide", &pid)
    }
    catch as e {
        QM_BACKUP_JOB := ""
        MsgBox("バックアップ処理を開始できませんでした。`n" e.Message, "バックアップ", "Icon!")
        return
    }
    timer := QM_BackupPoll.Bind(resultFile, pid, dest)
    QM_BACKUP_JOB := {result: resultFile, pid: pid, timer: timer}
    SetTimer(timer, 500)
    UI_Tip("バックアップを開始しました。処理中もスクリプトを使えます")
}

QM_BackupPoll(resultFile, pid, dest) {
    global QM_BACKUP_JOB
    if FileExist(resultFile) {
        try {
            result := FileRead(resultFile, "UTF-8")
            FileDelete(resultFile)
        } catch as e {
            SetTimer(QM_BACKUP_JOB.timer, 0)
            QM_BACKUP_JOB := ""
            MsgBox("バックアップ結果を読み取れませんでした。`n" e.Message, "バックアップ", "Icon!")
            return
        }
        SetTimer(QM_BACKUP_JOB.timer, 0)
        QM_BACKUP_JOB := ""
        fields := StrSplit(result, "`n")
        if (fields[1] = "OK") {
            removed := (fields.Length >= 2 && fields[2] != "") ? Integer(fields[2]) : 0
            UI_Tip("バックアップしました`n" dest (removed ? "`n古いもの " removed " 件を削除" : ""), 3000)
        } else {
            detail := (fields.Length >= 2) ? Trim(fields[2], "`r`n") : "詳細を取得できませんでした。"
            MsgBox("コピーまたは古いバックアップの整理に失敗しました。`n" detail, "バックアップ", "Icon!")
        }
        return
    }
    if !ProcessExist(pid) {
        SetTimer(QM_BACKUP_JOB.timer, 0)
        QM_BACKUP_JOB := ""
        MsgBox("バックアップ処理が結果を返さずに終了しました。`n" dest, "バックアップ", "Icon!")
    }
}

; 日時付きのバックアップのフォルダ名を古い順に返す
QM_BackupList(root) {
    names := ""
    loop files root "\autohotkey_*", "D"
        if RegExMatch(A_LoopFileName, "^autohotkey_\d{8}_\d{6}$")
            names .= (names = "" ? "" : "`n") A_LoopFileName
    return (names = "") ? [] : StrSplit(Sort(names), "`n")
}

; 最新のバックアップをデスクトップへ上書きで展開する。今の中身は先頭に「_old_」を付けたフォルダに 1 世代だけ避難する
QM_BackupRestore() {
    root := QM_BackupRoot()
    list := DirExist(root) ? QM_BackupList(root) : []
    if !list.Length {
        MsgBox("バックアップが見つかりません。`n" root, "ローカルに展開", "Icon!")
        return
    }
    src := root "\" list[list.Length]
    dest := QM_BackupLocalDir()
    SplitPath(dest, &name, &parent)
    old := parent "\_old_" name
    if (MsgBox(list[list.Length] " を`n" dest " に上書きで展開します。`n`n今の中身は " old " に避難します（前の避難分は消えます）。"
        , "ローカルに展開", "OKCancel Icon? Default2") != "OK")
        return
    if DirExist(dest) {
        try {
            if DirExist(old)
                DirDelete(old, true)
            DirCopy(dest, old)
        } catch as e {
            MsgBox("避難に失敗したので、展開をやめました。`n" e.Message, "ローカルに展開", "Icon!")
            return
        }
    }
    failed := 0
    loop files src "\*", "FR" {
        to := dest SubStr(A_LoopFileFullPath, StrLen(src) + 1)
        try {
            SplitPath(to, , &dir)
            DirCreate(dir)
            FileCopy(A_LoopFileFullPath, to, 1)
        } catch
            failed++                                           ; 使用中のファイル（読み込み中の DLL など）は飛ばす
    }
    if failed
        MsgBox("展開しましたが、" failed " 個のファイルは使用中などで上書きできませんでした。`n" dest, "ローカルに展開", "Icon!")
    else
        UI_Tip("展開しました`n" src "`n→ " dest, 3000)
}

;--- VS Code ------------------------------------------------------------------
; Ctrl+K に続けて key を送る（VS Code の 2 段階ショートカット）
QM_VSCodeChord(key, waitMs := 200) {
    SendInput("^k")
    Sleep(waitMs)
    SendInput(key)
}

;--- 仮想デスクトップ ---------------------------------------------------------
; 現在の番号と総数をレジストリから読む（現在の番号が分からなければ false）
QM_DesktopState(&cur, &count) {
    key := "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer"
    cur := 1, count := 1
    ids := ""
    try ids := RegRead(key "\VirtualDesktops", "VirtualDesktopIDs")
    if (StrLen(ids) < 32)                                        ; 一度も追加していないときは値がない
        return true
    count := StrLen(ids) // 32                                   ; GUID 1 個 = 16 バイト = 16 進 32 文字

    curId := ""
    try curId := RegRead(key "\VirtualDesktops", "CurrentVirtualDesktop")          ; Windows 11
    if (curId = "") {                                            ; Windows 10
        sid := 0
        DllCall("ProcessIdToSessionId", "UInt", DllCall("GetCurrentProcessId", "UInt"), "UInt*", &sid)
        try curId := RegRead(key "\SessionInfo\" sid "\VirtualDesktops", "CurrentVirtualDesktop")
    }
    loop count
        if (SubStr(ids, (A_Index - 1) * 32 + 1, 32) = curId) {
            cur := A_Index
            return true
        }
    return false
}

QM_DesktopMoveBy(d) {
    keys := (d > 0) ? "^#{Right}" : "^#{Left}"
    loop Abs(d) {
        SendInput(keys)
        Sleep(100)
    }
}

; 隣のデスクトップへ（carry = true ならアクティブなウィンドウも一緒に移動）
QM_DesktopStep(d, carry := false) {
    known := QM_DesktopState(&cur, &count)
    n := cur + d
    if (known && (n < 1 || n > count)) {
        UI_Tip((d > 0) ? "右側にデスクトップはありません" : "左側にデスクトップはありません")
        return
    }
    if carry
        QM_CarryWindow(() => QM_DesktopMoveBy(d))
    else
        QM_DesktopMoveBy(d)
    if known
        UI_Tip("デスクトップ " n " / " count)
}

; 新しいデスクトップを右端に作って切り替える（carry = true ならウィンドウも移動）
QM_DesktopNew(carry := false) {
    QM_DesktopState(&cur, &count)
    if carry
        QM_CarryWindow(() => SendInput("^#d"))
    else
        SendInput("^#d")
    UI_Tip("デスクトップを作成しました（" count + 1 " / " count + 1 "）")
}

; 今のデスクトップを閉じる（開いていたウィンドウは隣のデスクトップへ移る）
QM_DesktopClose() {
    if (QM_DesktopState(&cur, &count) && count <= 1) {
        UI_Tip("デスクトップが 1 つしかないため閉じられません")
        return
    }
    SendInput("^#{F4}")
    UI_Tip("デスクトップ " cur " を閉じました（残り " count - 1 " 個）")
}

QM_DesktopInfo() {
    if QM_DesktopState(&cur, &count)
        UI_Tip("現在のデスクトップ：" cur " / " count, 2500)
    else
        UI_Tip("仮想デスクトップの状態を取得できませんでした")
}

; アクティブなウィンドウを隠してから切り替え、切り替え先で表示し直す（表示した側のデスクトップに移る）
QM_CarryWindow(switchFn) {
    hwnd := WinExist("A")
    if (!hwnd || UI_IsShellWindow(hwnd)) {
        UI_Tip("移動できるウィンドウがありません")
        return
    }
    WinHide(hwnd)
    try {
        Sleep(50)
        switchFn()
        Sleep(250)
    } finally {
        WinShow(hwnd)
        try WinActivate(hwnd)
    }
}

; アクティブなウィンドウを閉じ、カーソル下のウィンドウにフォーカスする
Window_CloseAndFocus() {
    SendInput("!{F4}")
    Mouse_FocusUnderCursor()
}
