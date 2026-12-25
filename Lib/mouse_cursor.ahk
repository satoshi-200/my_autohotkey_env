#Requires AutoHotkey v2.0
;==============================================================================
; mouse_cursor.ahk
; キーボードでのマウス操作
;   MousePlain … カーソル移動（1 回押すごとに固定量、押しっぱなしで加速。移動量はモニターの画素数に連動）と
;                スクロール（1 回押すごとに 1 ノッチ）。キーリピート駆動
;   MouseBoost … 無変換を押している間、赤ポチ・マウスの移動量を増やす。Space を押している間は、移動をスクロールに変える
;   MouseNav   … ワープ（アクティブウィンドウ・モニターの中央、縦に並んだモニター、外付けモニターの中央）
;   Mouse_*    … 右クリックメニュー、カーソル下をアクティブに、ドラッグ開始／解除
; 使っていなかったタイマー駆動のなめらかな移動・スクロール、2 分割ジャンプ、四隅へのワープ、微小移動は
; Lib\archive\mouse_nav_timer.ahk に移した（設計の経緯の説明もそこにある）。
;==============================================================================
#Include %A_LineFile%\..\config.ahk
#Include %A_LineFile%\..\key_wait.ahk
#Include %A_LineFile%\..\ui_common.ahk
#Include %A_LineFile%\..\text_input.ahk


class MouseNav {
    ;--- 初期化（初回アクセス時に自動実行）-------------------------------------
    static __New() {
        DllCall("winmm\timeBeginPeriod", "UInt", 1)             ; タイマー分解能を 1ms に（window_switch.ahk の Sleep(1) もこれを前提にしている）
        OnExit((*) => (DllCall("winmm\timeEndPeriod", "UInt", 1), 0))
        hU := DllCall("GetModuleHandle", "Str", "user32", "Ptr")
        this._pGet := DllCall("GetProcAddress", "Ptr", hU, "AStr", "GetCursorPos", "Ptr")
        this._pSet := DllCall("GetProcAddress", "Ptr", hU, "AStr", "SetCursorPos", "Ptr")
        this._pt := Buffer(8, 0)
        InstallKeybdHook()                                      ; 物理キー状態の取得に必要
    }

    ;=== ワープ =================================================================

    ; アクティブウィンドウの中央へ移動
    ; 対象となるウィンドウがない場合（デスクトップ、タスクバー、最小化中など）は、
    ; カーソルのあるモニターの中央へ移動する
    static WarpToActiveWindow() {
        hwnd := DllCall("GetForegroundWindow", "Ptr")
        if this._IsWarpTarget(hwnd) {
            rc := UI_VisibleRect(hwnd)
            cx := (rc.l + rc.r) // 2
            cy := (rc.t + rc.b) // 2
            ; ウィンドウの中央がどのモニター上にもない場合は採用しない
            if DllCall("MonitorFromPoint", "Int64", (cy << 32) | (cx & 0xFFFFFFFF), "UInt", 0, "Ptr") {
                DllCall(this._pSet, "Int", cx, "Int", cy, "Int")
                return
            }
        }
        this.WarpToMonitorCenter()
    }

    ; カーソルのあるモニターの中央へ移動
    static WarpToMonitorCenter() {
        this._GetPos(&x, &y)
        r := this._MonitorRect(x, y)
        DllCall(this._pSet, "Int", (r.L + r.R) // 2, "Int", (r.T + r.B) // 2, "Int")
    }

    ; 次のモニターへ移動
    ; center = false : 現在と同じ相対位置へ
    ; center = true  : モニターの中央へ
    static WarpToNextMonitor(center := false) {
        mons := this._Monitors()
        if (mons.Length < 2)
            return
        this._GetPos(&x, &y)
        cur := 1
        for i, m in mons {
            if (x >= m.L && x < m.R && y >= m.T && y < m.B) {
                cur := i
                break
            }
        }
        a := mons[cur], b := mons[Mod(cur, mons.Length) + 1]
        if center {
            nx := (b.L + b.R) // 2
            ny := (b.T + b.B) // 2
        } else {
            nx := b.L + Round((x - a.L) / (a.R - a.L) * (b.R - b.L))
            ny := b.T + Round((y - a.T) / (a.B - a.T) * (b.B - b.T))
        }
        DllCall(this._pSet, "Int", nx, "Int", ny, "Int")
    }

    ; 外付けモニターの中央へ移動（外付けの間を左から右へ巡回。外付け以外からは最も左の外付けへ）
    ; 外付けが 1 台以下（内蔵＋外付けの 2 画面など）のときは、全モニターの中央を巡回する
    static WarpToExternalCenter() {
        mons := this._ExternalMonitors()
        if (mons.Length < 2)
            mons := this._Monitors()
        if !mons.Length
            return
        this._GetPos(&x, &y)
        next := 1
        for i, m in mons {
            if (x >= m.L && x < m.R && y >= m.T && y < m.B) {
                next := Mod(i, mons.Length) + 1
                break
            }
        }
        b := mons[next]
        DllCall(this._pSet, "Int", (b.L + b.R) // 2, "Int", (b.T + b.B) // 2, "Int")
    }

    ;=== 内部処理 ===============================================================

    ; 縦に並んだモニターへ移動：下にモニターがあれば下へ、なければ上へ（上下 2 段の配置で、上下を行き来する）。
    ; 上が複数あるとき（メインの上にサブ 2 台など）、下へ行く前にいたモニターに戻る。初めてなら、横方向の重なりが最も大きいもの
    ; center = true：モニターの中央へ、false：同じ相対位置へ
    static WarpVertical(center := true) {
        mons := this._Monitors()
        if (mons.Length < 2)
            return
        this._GetPos(&x, &y)
        a := ""
        for m in mons {
            if (x >= m.L && x < m.R && y >= m.T && y < m.B) {
                a := m
                break
            }
        }
        if !IsObject(a)
            return
        b := this._VerticalNeighbor(mons, a, 1)
        if IsObject(b)
            this._cameFrom := a
        else
            b := this._VerticalNeighbor(mons, a, -1)
        if !IsObject(b)
            return
        if center {
            nx := (b.L + b.R) // 2
            ny := (b.T + b.B) // 2
        } else {
            nx := b.L + Round((x - a.L) / (a.R - a.L) * (b.R - b.L))
            ny := b.T + Round((y - a.T) / (a.B - a.T) * (b.B - b.T))
        }
        DllCall(this._pSet, "Int", nx, "Int", ny, "Int")
    }

    ; a の下（dir = 1）または上（dir = -1）にあるモニターのうち、横方向の重なりが最も大きいもの（同じなら縦の距離、横の距離が近い順）。なければ ""
    static _VerticalNeighbor(mons, a, dir) {
        ay := (a.T + a.B) / 2, ax := (a.L + a.R) / 2
        best := "", bo := -1, bv := 0, bh := 0
        for m in mons {
            my := (m.T + m.B) / 2
            if ((my - ay) * dir <= 0)
                continue
            if (dir < 0 && IsObject(this._cameFrom) && m.L = this._cameFrom.L && m.T = this._cameFrom.T)
                return m
            ov := Max(0, Min(a.R, m.R) - Max(a.L, m.L))
            vd := Abs(my - ay), hd := Abs((m.L + m.R) / 2 - ax)
            if (ov > bo || (ov = bo && (vd < bv || (vd = bv && hd < bh))))
                best := m, bo := ov, bv := vd, bh := hd
        }
        return best
    }
    static _cameFrom := ""
    static _GetPos(&x, &y) {
        DllCall(this._pGet, "Ptr", this._pt, "Int")
        x := NumGet(this._pt, 0, "Int"), y := NumGet(this._pt, 4, "Int")
    }

    static _MoveBy(dx, dy) {
        this._GetPos(&x, &y)
        DllCall(this._pSet, "Int", x + dx, "Int", y + dy, "Int")
    }

    ; ワープ先として有効な通常ウィンドウかを判定する（デスクトップ・タスクバー・非表示・最小化中は除く）
    static _IsWarpTarget(hwnd) {
        return hwnd
            && DllCall("IsWindowVisible", "Ptr", hwnd)
            && !DllCall("IsIconic", "Ptr", hwnd)
            && !UI_IsShellWindow(hwnd)
    }

    ; カーソルのあるモニターの矩形（タスクバー含む全体）
    static _MonitorRect(x, y) => UI_MonitorRectFromPoint(x, y)

    ; 全モニターの矩形を「左端の小さい順、同じなら上端の小さい順」で返す。excluded にあるデバイス名（小文字）は除く
    static _Monitors(excluded := 0) {
        mons := []
        loop MonitorGetCount() {
            if (excluded && excluded.Has(StrLower(MonitorGetName(A_Index))))
                continue
            MonitorGet(A_Index, &l, &t, &r, &b)
            i := mons.Length + 1
            while (i > 1 && (mons[i - 1].L > l || (mons[i - 1].L = l && mons[i - 1].T > t)))
                i--
            mons.InsertAt(i, {L: l, T: t, R: r, B: b})
        }
        return mons
    }

    ; 内蔵ディスプレイ（ノート PC 本体）を除いたモニター。内蔵が判別できなければ全モニター
    static _ExternalMonitors() {
        mons := this._Monitors(this._InternalDeviceNames())
        return mons.Length ? mons : this._Monitors()
    }

    ; 内蔵接続（eDP 等）のモニターの GDI デバイス名（\\.\DISPLAYn、小文字）の集合
    static _InternalDeviceNames() {
        names := Map()
        if DllCall("GetDisplayConfigBufferSizes", "UInt", 2, "UInt*", &nP := 0, "UInt*", &nM := 0)   ; QDC_ONLY_ACTIVE_PATHS
            return names
        paths := Buffer(72 * nP, 0), modes := Buffer(64 * nM, 0)
        if DllCall("QueryDisplayConfig", "UInt", 2, "UInt*", &nP, "Ptr", paths, "UInt*", &nM, "Ptr", modes, "Ptr", 0)
            return names
        req := Buffer(84, 0)                                    ; DISPLAYCONFIG_SOURCE_DEVICE_NAME
        loop nP {
            p := paths.Ptr + 72 * (A_Index - 1)
            tech := NumGet(p, 36, "UInt")                       ; targetInfo.outputTechnology
            if (tech != 0x80000000 && tech != 11 && tech != 13) ; INTERNAL / DISPLAYPORT_EMBEDDED / UDI_EMBEDDED
                continue
            NumPut("UInt", 1, req, 0), NumPut("UInt", 84, req, 4)
            DllCall("RtlMoveMemory", "Ptr", req.Ptr + 8, "Ptr", p, "UPtr", 8)   ; sourceInfo.adapterId
            NumPut("UInt", NumGet(p, 8, "UInt"), req, 16)                       ; sourceInfo.id
            if !DllCall("DisplayConfigGetDeviceInfo", "Ptr", req)
                names[StrLower(StrGet(req.Ptr + 20, 32, "UTF-16"))] := true
        }
        return names
    }
}


;==============================================================================
; MousePlain : 以前のシンプルな動作（キーリピート駆動）
;------------------------------------------------------------------------------
; ・カーソル移動：1 回押すごとに MOVE_PX ジャンプ。押しっぱなし（キーリピート中）は
;   同方向の連続呼び出しに加速倍率（最大 MAX_ACCEL 倍）を掛ける。（旧 MoveCursorTo*2）
; ・スクロール  ：1 回押すごとにホイール SCROLL_NOTCH ノッチ。（旧 SendInput("{WheelUp 1}")）
; ・移動量はカーソルのあるモニターの画素数に比例して拡大する（SCALE_BY_MONITOR）。
; ※ MouseNav と違い、キーを離したことの検知やタイマーは使わない。
;==============================================================================
class MousePlain {
    ;--- 設定 -----------------------------------------------------------------
    static MOVE_PX          := 200   ; 1 回の移動量 [px]（BASE_W×BASE_H での値）
    static REPEAT_WINDOW    := 100   ; この ms 以内の再呼び出しを「押しっぱなし」とみなす
    static DIAG_WAIT        := 35    ; 斜め移動用：最初の 1 回の移動を待つ ms（2 つ目のキーを受ける時間）
    static MAX_ACCEL        := 4.0   ; 加速の上限倍率
    static ACCEL_STEP       := 0.35  ; 1 回あたりの加速量
    static SCROLL_NOTCH     := 1     ; 1 回のスクロール量 [ノッチ]

    static SCALE_BY_MONITOR := true  ; 移動量をモニターの画素数に連動させる（false で固定値）
    static BASE_W           := 1920  ; 基準モニターの幅 [px]
    static BASE_H           := 1080  ; 基準モニターの高さ [px]

    ;--- 内部状態 -------------------------------------------------------------
    static _lastTick := 0, _lastDX := 0, _lastDY := 0, _accel := 1.0

    ; 1 回分の移動（dx, dy は基準モニターでの px。accelerate = false で加速なし）
    static Move(dx, dy, accelerate := true) {
        if accelerate {
            now := A_TickCount
            if (now - this._lastTick <= this.REPEAT_WINDOW && dx = this._lastDX && dy = this._lastDY)
                this._accel := Min(this._accel + this.ACCEL_STEP, this.MAX_ACCEL)
            else
                this._accel := 1.0
            this._lastTick := now, this._lastDX := dx, this._lastDY := dy
        } else {
            this._accel := 1.0, this._lastTick := 0
        }
        k := this._accel * this._MonitorScale()
        ; API アドレス・座標系は MouseNav と共通のものを使う
        MouseNav._MoveBy(Round(dx * k), Round(dy * k))
    }

    ; 1 回分のスクロール（dir: "Up"/"Down"/"Left"/"Right"）
    static Scroll(dir) => SendInput("{Wheel" dir " " this.SCROLL_NOTCH "}")

    ; カーソルのあるモニターの拡大倍率（対角線の画素数 ÷ 基準モニターの対角線）
    static _MonitorScale() {
        if !this.SCALE_BY_MONITOR
            return 1.0
        MouseNav._GetPos(&x, &y)
        r := MouseNav._MonitorRect(x, y)
        w := r.R - r.L, h := r.B - r.T
        if (w <= 0 || h <= 0)
            return 1.0
        return Sqrt(w * w + h * h) / Sqrt(this.BASE_W ** 2 + this.BASE_H ** 2)
    }
}

;==============================================================================
; MouseBoost : 無変換を押している間、赤ポチ・マウスを速くする
;------------------------------------------------------------------------------
; 押している間だけ Raw Input で装置の移動量（カウント）を受け取り、その (MOUSEBOOST_FACTOR - 1) 倍を相対移動で足す。
; 元の移動はそのまま通す。座標を扱わないのでモニターの拡大率に左右されず、フックも使わないので本体が忙しくてもマウスは止まらない。
; 足す移動も Windows の速度・加速を通るので、倍率は目安。自分が送った移動（hDevice = 0）は数えない。
; Space を押している間（組み合わせを使っていない間）は、同じ Raw Input の移動量をスクロールに変え、カーソルは ClipCursor で 1 画素に留める。
; 押した直後からカーソルを留めるので、長押しになる前に少し動くことがない。スクロールした Space は、離しても空白を入れない。
;==============================================================================
class MouseBoost {
    static _on := false, _rx := 0.0, _ry := 0.0, _scroll := false, _sx := 0, _sy := 0, _spaceT := 0, _spaceUsed := false

    static Start() {
        OnMessage(0x00FF, (w, l, *) => this._OnInput(l))   ; WM_INPUT
        OnMessage(0x0218, (w, l, *) => this._PowerBroadcast(w, l))
        ; Modern Standby の機種では復帰の通知（PBT_APMRESUME*）が来ないので、ロック解除でも後始末する
        DllCall("wtsapi32\WTSRegisterSessionNotification", "Ptr", A_ScriptHwnd, "UInt", 0)
        OnMessage(0x02B1, (w, *) => (w = 0x8 ? SetTimer(() => this._RecoverAfterSleep("unlock"), -250) : 0))   ; WM_WTSSESSION_CHANGE / WTS_SESSION_UNLOCK
        OnExit((*) => (DllCall("ClipCursor", "Ptr", 0), 0))
        SetTimer(() => this._Check(), 10)
    }

    static _PowerBroadcast(event, *) {
        ; スリープ復帰直後は Raw Input やキー離し通知が失われることがある。電源状態の変化だけでは後始末しない。
        if (event = 0x7 || event = 0x12)   ; PBT_APMRESUMESUSPEND / PBT_APMRESUMEAUTOMATIC
            SetTimer(() => this._RecoverAfterSleep(event), -250)
    }

    static _RecoverAfterSleep(event := 0) {
        ; 押されたままの状態が残っていたかを、あとで調べられるように記録する
        path := A_Temp "\ahk_recover.log"
        try {
            if (FileExist(path) && FileGetSize(path) >= 1048576)
                FileMove(path, path ".1", true)
            FileAppend(FormatTime(, "yyyy-MM-dd HH:mm:ss") " " (IsInteger(event) ? "power=0x" Format("{:X}", event) : event)
                . " shiftHold=" ShiftHold_on " drag=" Mouse_dragging " hold=" Mouse_holdKey " wait=" IH_waiting
                . " LShift=" GetKeyState("LShift") " LButton=" GetKeyState("LButton") " Ctrl=" GetKeyState("Ctrl") "`n"
                , path, "UTF-8")
        } catch OSError as e {
            OutputDebug("復帰ログの記録に失敗：" e.Message)
        }
        this._SetScroll(false)
        Mouse_ReleaseTransient()
        IH_ResetAfterPowerResume()
        ShiftHold_Stop()
        if this._on {
            this._Register(false)
            this._Register(true)
        }
    }

    static _Check() {
        scroll := this._WantScroll()
        want := scroll || (MOUSEBOOST_FACTOR > 1 && GetKeyState("vk1D", "P"))
        if (want != this._on)
            this._Register(want)
        if (scroll != this._scroll)
            this._SetScroll(scroll)
    }

    ; Space を押していて、その間に組み合わせ・入力待ち・ドラッグがない
    static _WantScroll() {
        global SpaceScroll_used
        if (!SPACESCROLL_ENABLED || !GetKeyState("vk20", "P")) {
            this._spaceT := 0
            return false
        }
        if !this._spaceT {
            this._spaceT := A_TickCount, this._spaceUsed := false
            SpaceScroll_used := false
        }
        else if (A_TickCount - this._spaceT >= INPUT_MAX_MS
            || (A_ThisHotkey != "" && A_TimeSinceThisHotkey < A_TickCount - this._spaceT))
            this._spaceUsed := true                     ; 時間切れ・組み合わせの後は離すまで固定し直さない
        return !this._spaceUsed && !IH_waiting && !Mouse_dragging
    }

    static _SetScroll(on) {
        this._scroll := on, this._sx := 0, this._sy := 0
        if !on
            return DllCall("ClipCursor", "Ptr", 0)
        MouseNav._GetPos(&x, &y)
        rc := Buffer(16, 0)
        NumPut("Int", x, "Int", y, "Int", x + 1, "Int", y + 1, rc)
        DllCall("ClipCursor", "Ptr", rc)
    }

    ; 移動量を SPACESCROLL_COUNTS ごとにホイール 1 ノッチへ（下へ動かせば下、右へ動かせば右）
    static _ScrollBy(dx, dy) {
        global SpaceScroll_used
        n := Max(1, SPACESCROLL_COUNTS)
        this._sx += dx, this._sy += dy
        nx := Integer(this._sx / n), ny := Integer(this._sy / n)
        this._sx -= nx * n, this._sy -= ny * n
        if (nx || ny)
            SpaceScroll_used := true
        if ny
            SendInput("{Wheel" (ny > 0 ? "Down" : "Up") " " Abs(ny) "}")
        if nx
            SendInput("{Wheel" (nx > 0 ? "Right" : "Left") " " Abs(nx) "}")
    }

    ; RAWINPUTDEVICE { usUsagePage, usUsage, dwFlags, hwndTarget }。RIDEV_INPUTSINK = 0x100（背面でも受け取る）、RIDEV_REMOVE = 1
    static _Register(on) {
        this._on := on, this._rx := 0.0, this._ry := 0.0
        rid := Buffer(8 + A_PtrSize, 0)
        NumPut("UShort", 1, "UShort", 2, "UInt", on ? 0x100 : 0x1, "Ptr", on ? A_ScriptHwnd : 0, rid)
        DllCall("RegisterRawInputDevices", "Ptr", rid, "UInt", 1, "UInt", rid.Size)
    }

    static _OnInput(hRaw) {
        static buf := Buffer(48, 0), hs := 8 + 2 * A_PtrSize   ; RAWINPUTHEADER の大きさ。RAWMOUSE はその後ろ
        if !this._on
            return
        size := buf.Size
        if (DllCall("GetRawInputData", "Ptr", hRaw, "UInt", 0x10000003, "Ptr", buf, "UInt*", &size, "UInt", hs) = -1)   ; RID_INPUT
            return
        if (NumGet(buf, 0, "UInt") != 0 || !NumGet(buf, 8, "Ptr") || (NumGet(buf, hs, "UShort") & 1))   ; マウス以外・自分が送った移動・絶対座標
            return
        dx := NumGet(buf, hs + 12, "Int"), dy := NumGet(buf, hs + 16, "Int")
        if this._scroll
            return this._ScrollBy(dx, dy)
        if (MOUSEBOOST_FACTOR <= 1 || !GetKeyState("vk1D", "P"))
            return
        k := MOUSEBOOST_FACTOR - 1
        this._rx += dx * k, this._ry += dy * k
        ex := Integer(this._rx), ey := Integer(this._ry)
        this._rx -= ex, this._ry -= ey
        if (ex || ey)
            DllCall("mouse_event", "UInt", 0x0001, "Int", ex, "Int", ey, "UInt", 0, "UPtr", 0)   ; MOUSEEVENTF_MOVE（相対）
    }
}

;==============================================================================
; 呼び出し用ラッパー（引数なしで呼べる）
;==============================================================================
MOUSEBOOST_FACTOR := 3.0                                ; 無変換を押している間の赤ポチ・マウスの速さの倍率（目安。1 以下で無効）
SPACESCROLL_ENABLED := true                             ; Space を押している間、カーソルを動かす代わりにスクロールする
SpaceScroll_used := false                               ; 今の Space でスクロールした（離しても空白を入れない）
SPACESCROLL_COUNTS := 40                                ; ホイール 1 ノッチあたりの移動量（装置のカウント。小さいほど速い）
MouseBoost.Start()

;--- MouseNav（ワープ）--------------------------------------------------------
MouseNav_WarpWindow()        => MouseNav.WarpToActiveWindow()
MouseNav_WarpCenter()        => MouseNav.WarpToMonitorCenter()
MOUSENAV_VERTICAL_CENTER := true                        ; true：縦のモニターの中央へ、false：同じ相対位置へ
MouseNav_WarpVertical() {
    MouseNav.WarpVertical(MOUSENAV_VERTICAL_CENTER)
    Mouse_FocusUnderCursor()
}
MouseNav_WarpExternalCenter() {
    MouseNav.WarpToExternalCenter()
    Mouse_FocusUnderCursor()
}

;--- MousePlain（キーリピート駆動・シンプル）-----------------------------------
; カーソル移動（1 回押すごとに固定量、押しっぱなしで加速）
MousePlain_Left()            => MousePlain.Move(-MousePlain.MOVE_PX, 0)
MousePlain_Right()           => MousePlain.Move( MousePlain.MOVE_PX, 0)
MousePlain_Up()              => MousePlain.Move(0, -MousePlain.MOVE_PX)
MousePlain_Down()            => MousePlain.Move(0,  MousePlain.MOVE_PX)
; 無変換 + f/d/s/a の同時押しで斜め移動（f=右 d=下 s=上 a=左）。最初の 1 回だけ DIAG_WAIT ms 待って、そのとき押されているキーで向きを決める
MousePlain_Dir(key) {
    static pending := false, last := Map()
    now := A_TickCount
    repeat := last.Has(key) && now - last[key] < 150
    last[key] := now
    if pending
        return                                          ; 先に押したキーの処理が、このキーも含めて動かす
    if !repeat {
        pending := true
        Sleep(MousePlain.DIAG_WAIT)
        pending := false
    }
    dx := GetKeyState("f", "P") - GetKeyState("a", "P")
    dy := GetKeyState("d", "P") - GetKeyState("s", "P")
    if (dx = 0 && dy = 0)
        return
    k := (dx != 0 && dy != 0) ? 0.7071 : 1
    MousePlain.Move(dx * MousePlain.MOVE_PX * k, dy * MousePlain.MOVE_PX * k)
}
; スクロール（1 回押すごとにホイール SCROLL_NOTCH ノッチ）
MousePlain_ScrollUp()        => MousePlain.Scroll("Up")
MousePlain_ScrollDown()      => MousePlain.Scroll("Down")
MousePlain_ScrollLeft()      => MousePlain.Scroll("Left")
MousePlain_ScrollRight()     => MousePlain.Scroll("Right")


;==============================================================================
; そのほかのマウス操作
;==============================================================================

; 右クリックメニュー（アプリケーションキー）を開く
Mouse_ContextMenu() {
    Ime_Alnum()
    SendInput("{vk5Dsc15D}")
}

; 選択中の項目の拡張右クリックメニュー（Shift+右クリックで出る従来のメニュー）。マウスの位置でなく選択中の項目に対して開く。
; エクスプローラー・デスクトップだけ。ほかのウィンドウでは Shift+F10 を送る。何も選んでいなければフォルダーの背景のメニュー
; 項目を選んでいれば、その位置で Shift+右クリックしてエクスプローラーに出させる（Mouse_ShiftClickFocusedItem）。背景・項目が見えないときだけ自分で出す
MOUSE_MENU_TIMER_ID := 0x4D43                                           ; メニュー表示中に Space+Caps を見張るタイマー
Mouse_ContextMenuMore() {
    hwnd := WinExist("A")
    win := Mouse_ShellWindow(hwnd)
    if !win {
        SendInput("+{F10}")
        return
    }
    static IID_IShellBrowser := "{000214E2-0000-0000-C000-000000000046}"
    static IID_IContextMenu := Mouse_Guid("{000214E4-0000-0000-C000-000000000046}")
    try {
        sel := 0
        try sel := win.Document.SelectedItems().Count
        if (sel && Mouse_ShiftClickFocusedItem(hwnd))
            return
        sb := ComObjQuery(win, IID_IShellBrowser, IID_IShellBrowser)
        ComCall(15, sb, "Ptr*", &sv := 0)                               ; IShellBrowser::QueryActiveShellView
        sv := ComValue(13, sv)
        ComCall(15, sv, "UInt", sel ? 1 : 0, "Ptr", IID_IContextMenu, "Ptr*", &cm := 0)   ; IShellView::GetItemObject（SVGIO_SELECTION / BACKGROUND）
        cm := ComValue(13, cm)
    } catch {
        SendInput("+{F10}")
        return
    }
    ; 「送る」などのサブメニューは、メニューのメッセージを IContextMenu3 / 2 に渡さないと中身が出ない
    cm3 := 0, cm2 := 0
    try cm3 := ComObjQuery(cm, "{BCFCE0A0-EC17-11D0-8D10-00A0C90F2719}")
    if !cm3
        try cm2 := ComObjQuery(cm, "{000214F4-0000-0000-C000-000000000046}")
    ; QueryContextMenu（CMF_EXTENDEDVERBS = Shift を押したとき）。シェル拡張のどれかが失敗を返しても項目は入るので、戻り値でなく項目の数で判断する
    hMenu := DllCall("CreatePopupMenu", "Ptr")
    ComCall(3, cm, "Ptr", hMenu, "UInt", 0, "UInt", 1, "UInt", 0x7FFF, "UInt", 0x100, "Int")
    if (DllCall("GetMenuItemCount", "Ptr", hMenu) <= 0) {
        DllCall("DestroyMenu", "Ptr", hMenu)
        SendInput("+{F10}")
        return
    }
    Mouse_FocusedPoint(&x, &y)
    ; メニューを出している間はこのスレッドが止まり、ツールチップを消すタイマーも Space+Caps のホットキーも動かない。
    ; ツールチップは先に消し、Space+Caps は Windows のタイマー（WM_TIMER は止まらない）で見張って閉じる
    UI_TipClear()
    handler := Mouse_ShellMenuMsg.Bind(cm3, cm2)
    msgs := [0x117, 0x2B, 0x2C, 0x120, 0x113]                           ; WM_INITMENUPOPUP, WM_DRAWITEM, WM_MEASUREITEM, WM_MENUCHAR, WM_TIMER
    for m in msgs
        OnMessage(m, handler)
    DllCall("SetForegroundWindow", "Ptr", A_ScriptHwnd)                 ; 前面にしないと、メニューの外を押しても閉じない
    DllCall("SetTimer", "Ptr", A_ScriptHwnd, "UPtr", MOUSE_MENU_TIMER_ID, "UInt", 50, "Ptr", 0)
    cmd := DllCall("TrackPopupMenuEx", "Ptr", hMenu, "UInt", 0x102, "Int", x, "Int", y, "Ptr", A_ScriptHwnd, "Ptr", 0, "UInt")   ; TPM_RETURNCMD | TPM_RIGHTBUTTON
    DllCall("KillTimer", "Ptr", A_ScriptHwnd, "UPtr", MOUSE_MENU_TIMER_ID)
    for m in msgs
        OnMessage(m, handler, 0)
    DllCall("PostMessage", "Ptr", A_ScriptHwnd, "UInt", 0, "Ptr", 0, "Ptr", 0)
    try WinActivate("ahk_id " hwnd)
    if cmd {
        ici := Buffer(16 + 5 * A_PtrSize, 0)                            ; CMINVOKECOMMANDINFO
        NumPut("UInt", ici.Size, ici, 0)
        NumPut("Ptr", hwnd, ici, 8)
        NumPut("Ptr", cmd - 1, ici, 8 + A_PtrSize)                      ; lpVerb（コマンド番号）
        NumPut("Int", 1, ici, 8 + 4 * A_PtrSize)                        ; nShow = SW_SHOWNORMAL
        try ComCall(4, cm, "Ptr", ici)                                  ; InvokeCommand
    }
    DllCall("DestroyMenu", "Ptr", hMenu)
}

; フォーカスのある項目（一覧の項目のときだけ）の中央で Shift+右クリックし、エクスプローラー自身に拡張メニューを出させる。
; 自分でメニューを出す（TrackPopupMenuEx）と、表示中に Space を押した時点で閉じ、Space+k l の矢印が使えないため。項目でなければ false
; Shift+F10 では普通の右クリックメニューになる（拡張の項目が出ない）ので、右クリックを使う
Mouse_ShiftClickFocusedItem(hwnd) {
    x := y := 0, ok := false
    try {
        ComCall(8, UI_Uia(), "Ptr*", &el := 0)                          ; IUIAutomation::GetFocusedElement
        if el {
            ComCall(21, el, "Int*", &ctype := 0)                        ; get_CurrentControlType
            rc := Buffer(16, 0)
            ComCall(43, el, "Ptr", rc)                                  ; get_CurrentBoundingRectangle
            ObjRelease(el)
            l := NumGet(rc, 0, "Int"), t := NumGet(rc, 4, "Int"), r := NumGet(rc, 8, "Int"), b := NumGet(rc, 12, "Int")
            if ((ctype = 50007 || ctype = 50029) && r > l && b > t)      ; ListItem / DataItem
                x := (l + r) // 2, y := (t + b) // 2, ok := true
        }
    }
    if !ok
        return false
    wr := Buffer(16, 0)
    DllCall("GetWindowRect", "Ptr", hwnd, "Ptr", wr)
    if (x < NumGet(wr, 0, "Int") || y < NumGet(wr, 4, "Int") || x >= NumGet(wr, 8, "Int") || y >= NumGet(wr, 12, "Int"))
        return false                                                    ; 項目が見えていない
    ; まず、カーソルを動かさずに右クリックを項目の窓へ直接送る（Shift は拡張メニューにするため押しておく）。出なければ実際にクリックする
    target := DllCall("WindowFromPoint", "Int64", (y << 32) | (x & 0xFFFFFFFF), "Ptr")
    if target {
        cp := Buffer(8, 0)
        NumPut("Int", x, "Int", y, cp)
        DllCall("ScreenToClient", "Ptr", target, "Ptr", cp)
        lp := (NumGet(cp, 4, "Short") << 16) | (NumGet(cp, 0, "Short") & 0xFFFF)
        SendInput("{Shift down}")
        try {
            PostMessage(0x204, 0x6, lp, , "ahk_id " target)             ; WM_RBUTTONDOWN（MK_RBUTTON | MK_SHIFT）
            PostMessage(0x205, 0x4, lp, , "ahk_id " target)             ; WM_RBUTTONUP（MK_SHIFT）
            shown := WinWait("ahk_class #32768", , 1.5)
        } finally {
            SendInput("{Shift up}")
        }
        if shown
            return true
    }
    pt := Buffer(8, 0)
    DllCall("GetCursorPos", "Ptr", pt)
    DllCall("SetCursorPos", "Int", x, "Int", y)
    SendInput("+{RButton}")
    WinWait("ahk_class #32768", , 1)
    DllCall("SetCursorPos", "Int", NumGet(pt, 0, "Int"), "Int", NumGet(pt, 4, "Int"))   ; マウスを元の位置へ戻す
    return true
}

; エクスプローラー（Windows 11 のタブなら前面のタブ）・デスクトップの Shell.Application のウィンドウ。ほかは 0
Mouse_ShellWindow(hwnd) {
    static IID_IShellBrowser := "{000214E2-0000-0000-C000-000000000046}"
    cls := WinGetClass("ahk_id " hwnd)
    wins := ComObject("Shell.Application").Windows
    if (cls = "Progman" || cls = "WorkerW") {
        h := Buffer(4, 0)
        try return wins.FindWindowSW(0, 0, 8, ComValue(0x4003, h.Ptr), 1)   ; SWC_DESKTOP, SWFO_NEEDDISPATCH
        return 0
    }
    if (cls != "CabinetWClass")
        return 0
    tab := 0
    try tab := ControlGetHwnd("ShellTabWindowClass1", "ahk_id " hwnd)
    for w in wins {
        try {
            if (w.HWND != hwnd)
                continue
            if tab {
                sb := ComObjQuery(w, IID_IShellBrowser, IID_IShellBrowser)
                ComCall(3, sb, "Ptr*", &t := 0)                         ; IOleWindow::GetWindow（タブのウィンドウ）
                if (t != tab)
                    continue
            }
            return w
        }
    }
    return 0
}

; メニューを出す位置：フォーカスのある項目の中央（取れなければマウスの位置）
Mouse_FocusedPoint(&x, &y) {
    pt := Buffer(8, 0)
    DllCall("GetCursorPos", "Ptr", pt)
    x := NumGet(pt, 0, "Int"), y := NumGet(pt, 4, "Int")
    try {
        ComCall(8, UI_Uia(), "Ptr*", &el := 0)                          ; IUIAutomation::GetFocusedElement
        if el {
            rc := Buffer(16, 0)
            try ComCall(43, el, "Ptr", rc)                              ; get_CurrentBoundingRectangle
            ObjRelease(el)
            l := NumGet(rc, 0, "Int"), t := NumGet(rc, 4, "Int"), r := NumGet(rc, 8, "Int"), b := NumGet(rc, 12, "Int")
            if (r > l && b > t)
                x := (l + r) // 2, y := (t + b) // 2
        }
    }
}

; 拡張メニューを出している間、メニューのメッセージをシェルの IContextMenu3 / 2 に渡す
Mouse_ShellMenuMsg(cm3, cm2, wParam, lParam, msg, hwnd) {
    if (hwnd != A_ScriptHwnd)
        return
    if (msg = 0x113) {
        if (wParam != MOUSE_MENU_TIMER_ID)
            return
        if GetKeyState("vk20", "P") && GetKeyState("sc03A", "P")
            DllCall("EndMenu")
        return 0
    }
    if cm3 {
        try {
            ComCall(7, cm3, "UInt", msg, "Ptr", wParam, "Ptr", lParam, "Ptr*", &res := 0)   ; HandleMenuMsg2
            return res
        }
    }
    else if (cm2 && msg != 0x120) {
        try {
            ComCall(6, cm2, "UInt", msg, "Ptr", wParam, "Ptr", lParam)  ; HandleMenuMsg
            return (msg = 0x117) ? 0 : 1
        }
    }
}

Mouse_Guid(str) {
    buf := Buffer(16, 0)
    DllCall("ole32\CLSIDFromString", "Str", str, "Ptr", buf)
    return buf
}

; マウスカーソル下のウィンドウをアクティブにする。ドラッグ中（Caps → b / n、押している間のクリック）は、前面を替えるとドラッグが切れるので何もしない
Mouse_FocusUnderCursor() {
    if (Mouse_dragging || Mouse_holdDown)
        return
    MouseGetPos(, , &winID)
    if (!winID || WinActive("ahk_id " winID))
        return
    ; 前面化は「最後に入力を受けたプロセス」にしか許されないので、空のマウス入力を送って権利を得る
    mi := Buffer(A_PtrSize = 8 ? 40 : 28, 0)                    ; INPUT_MOUSE、移動量 0
    DllCall("SendInput", "UInt", 1, "Ptr", mi, "Int", mi.Size)
    DllCall("SetForegroundWindow", "Ptr", winID)
    if !WinActive("ahk_id " winID)
        try WinActivate("ahk_id " winID)
}

; 左ボタンの押しっぱなし／解除を切り替える（ドラッグ用）。ドラッグ中は Esc / Space+Caps でキャンセル
Mouse_dragging := false

Mouse_ToggleDrag() {
    global Mouse_dragging
    if Mouse_dragging {
        Click("Up")
        Mouse_dragging := false
        UI_TipFlash("Released", 3000)
    } else {
        Click("Down")
        Mouse_dragging := true
        UI_TipFlash("Holding", 3000)
    }
}

Mouse_IsDragging() => Mouse_dragging

Mouse_CancelDrag() {
    global Mouse_dragging
    Click("Up")
    Mouse_dragging := false
    UI_TipFlash("Canceled", 2000)
}

; key（物理キー）を押している間だけ左ボタンを押す（ドラッグ＆ドロップ用）。ctrl で Ctrl も押す。ドラッグ中なら解除だけする
Mouse_holdKey := ""
Mouse_holdDown := false
Mouse_holdCtrl := false
Mouse_holdSince := 0

Mouse_HoldLeft(key, ctrl := false) {
    global Mouse_holdKey, Mouse_holdDown, Mouse_holdCtrl, Mouse_holdSince
    if (Mouse_holdKey != "")                            ; キーの連打（リピート）は無視
        return
    Mouse_holdKey := key
    Mouse_holdSince := A_TickCount
    Mouse_holdCtrl := ctrl && !Mouse_dragging
    Mouse_holdDown := !Mouse_dragging
    try {
        if Mouse_dragging {
            Mouse_ToggleDrag()
        } else {
            if ctrl
                SendInput("{Ctrl down}")
            Click("Down")
        }
        SetTimer(Mouse_HoldCheck, 10)
    } catch {
        Mouse_ReleaseTransient()
        throw
    }
}

Mouse_HoldCheck() {
    global Mouse_holdKey, Mouse_holdDown, Mouse_holdCtrl
    if (A_TickCount - Mouse_holdSince < INPUT_MAX_MS && GetKeyState(Mouse_holdKey, "P"))
        return
    SetTimer(Mouse_HoldCheck, 0)
    if Mouse_holdDown {
        Click("Up")
        if Mouse_holdCtrl
            SendInput("{Ctrl up}")
    }
    Mouse_holdKey := ""
    Mouse_holdDown := false                             ; 残すと Mouse_FocusUnderCursor がドラッグ中と見て何もしなくなる
    Mouse_holdCtrl := false
}

; スリープやスクリプト終了で離し通知を失った場合でも、人工的な押下を戻す
Mouse_ReleaseTransient() {
    global Mouse_holdKey, Mouse_holdDown, Mouse_holdCtrl, Mouse_dragging
    if (Mouse_holdDown || Mouse_dragging)
        Click("Up")
    if Mouse_holdCtrl
        SendInput("{Ctrl up}")
    Mouse_holdKey := ""
    Mouse_holdDown := false
    Mouse_holdCtrl := false
    Mouse_dragging := false
    SetTimer(Mouse_HoldCheck, 0)
}

OnExit((*) => Mouse_ReleaseTransient())

#HotIf Mouse_IsDragging() && !IH_waiting
Esc:: Mouse_CancelDrag()
vk20 & sc03A:: Mouse_CancelDrag()                   ; Space+Caps
#HotIf
