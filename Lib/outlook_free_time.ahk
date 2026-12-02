#Requires AutoHotkey v2.0
;==============================================================================
; outlook_free_time.ahk
; Outlook（クラシック）の既定の予定表から空き時間を作り、クリップボードへコピーする。関数は OFT_ / OutlookFreeTime_ で始める
;   OutlookFreeTime_Run()  … クイックメニュー（アプリ特有機能）から呼ぶ。始点と日数を選んでから取得する
;       ↓ / ↑（Space+k l なども）  始点を次の営業日へ進める / 前へ戻す（今日より前には戻らない）
;       → / ←                        日数を増やす / 減らす
;       d / s                         最低限の時間を 30 分増やす / 減らす（30 分～3 時間 30 分）
;       Enter                         取得してコピー      Esc / Caps  やめる
;   OutlookFreeTime_RunGroup()  … 関係者と自分の共通の空き時間。先に関係者のアドレスを貼り付け（Outlook の予定で
;       右クリック → コピーした「名前 <アドレス>」をそのまま。複数可）、Enter のあとは上と同じ操作
;       相手の予定は Outlook の空き時間情報（FreeBusy。15 分単位）から取る
;==============================================================================
#Include %A_LineFile%\..\ui_common.ahk
#Include %A_LineFile%\..\key_mode.ahk

OFT_WORK_START := "10:00"                         ; 空き時間を探す範囲の始まり（H:mm）
OFT_WORK_END := "17:00"                           ; 空き時間を探す範囲の終わり（H:mm）
OFT_LUNCH_ENABLED := true                         ; 昼休みを空き時間から除く
OFT_LUNCH_START := "12:00"                        ; 昼休みの始まり（H:mm）
OFT_LUNCH_END := "13:00"                          ; 昼休みの終わり（H:mm）
OFT_DAYS := 10                                    ; 呼び出したときの日数（営業日。土日は除く。共通の空き時間も同じ）
OFT_MIN_SLOT := 60                                ; 呼び出したときの最低限の時間 [分]（30 分単位。これ未満の空きは出さない）
OFT_BUFFER := 0                                   ; 予定の前後に空ける分数
OFT_TENTATIVE_FREE := false                       ; 「仮の予定」を空きとして扱う
OFT_DAYS_MAX := 60
OFT_SLOT_STEP := 30
OFT_SLOT_MAX := 210
OFT_FB_STEP := 15                                 ; 相手の空き時間情報の 1 文字あたりの分

OutlookFreeTime_Run() => _OFT_Start([], OFT_DAYS)

OutlookFreeTime_RunGroup() {
    people := OFT_AskPeople()
    if people.Length
        _OFT_Start(people, OFT_DAYS)
}

_OFT_Start(people, days) {
    global OFT_DAYS_MAX, OFT_MIN_SLOT
    st := {start: SubStr(A_Now, 1, 8) "000000", days: Max(1, Min(OFT_DAYS_MAX, days)), people: people}
    st.today := st.start
    st.label := people.Length ? "共通の空き時間" : "空き時間"
    st.minSlot := OFT_ClampSlot(Round(OFT_MIN_SLOT / OFT_SLOT_STEP) * OFT_SLOT_STEP)
    IHM_Run(st, {message: _OFT_Message, onKey: _OFT_OnKey, onStart: _OFT_Tip})
    if (st.result != "run")
        return
    try {
        text := OutlookFreeTime_BuildText(st.start, st.days, st.minSlot, people)
    } catch as e {
        MsgBox(st.label "を取得できませんでした。`n" e.Message, "Outlook " st.label)
        return
    }
    if (text = "") {
        UI_Tip(st.label "がありません", 2000)
        return
    }
    A_Clipboard := text
    UI_Tip(st.label "をコピーしました", 1500)
}

; 関係者のアドレスを貼り付ける窓。クリップボードにアドレスがあれば最初から入れる（なければ前回の入力）
OFT_AskPeople() {
    static last := ""
    clip := A_Clipboard
    res := {text: ""}
    dlg := Gui("+AlwaysOnTop", "Outlook 共通の空き時間")
    dlg.SetFont("s10")
    dlg.AddText("w460", "関係者を貼り付けてください（Outlook の予定を右クリック → コピーしたもの。複数可）。`n続けて貼り付ければよく、区切りは空白・読点など何でも可。改行は Ctrl+Enter。`n自分の予定は自動で含めます。Enter：次へ　Esc：やめる")
    ed := dlg.AddEdit("w460 r8 -WantReturn", OFT_ParseAddresses(clip).Length ? clip : last)
    dlg.AddButton("Default w100", "次へ").OnEvent("Click", (*) => (res.text := ed.Value, dlg.Destroy()))
    dlg.OnEvent("Escape", (*) => dlg.Destroy())
    dlg.OnEvent("Close", (*) => dlg.Destroy())
    dlg.Show()
    hwnd := dlg.Hwnd
    WinWaitClose("ahk_id " hwnd)
    people := OFT_ParseAddresses(res.text)
    if people.Length
        last := res.text
    else if (res.text != "")
        UI_Tip("メールアドレスが見つかりません", 2000)
    return people
}

; 文字列からメールアドレスを順に取り出す（同じものは 1 つに）
OFT_ParseAddresses(text) {
    found := [], seen := Map()
    seen.CaseSense := false
    pos := 1
    while (pos := RegExMatch(text, "[\w.%+'-]+@[\w-]+(?:\.[\w-]+)+", &m, pos)) {
        if !seen.Has(m[0]) {
            seen[m[0]] := true
            found.Push(m[0])
        }
        pos += m.Len[0]
    }
    return found
}

_OFT_Message(st) {
    switch st.result {
        case "run":     return "📅 [" st.label "] 取得しています…"
        case "timeout": return "❌ [" st.label "] タイムアウト"
        case "error":   return "⚠️ [" st.label "] 失敗：" st.err
        default:        return "✅ [" st.label "] やめました"
    }
}

_OFT_Tip(st) {
    first := OFT_NextBusinessDay(st.start, 0)
    head := st.people.Length ? "👥 共通の空き時間（自分＋" st.people.Length " 人）：" : "📅 空き時間："
    IHM_Tip(st, head OFT_FormatDay(first) " から " st.days " 営業日　最低 " OFT_FormatSpan(st.minSlot)
        , "↓ ↑：始点を進める・戻す`n→ ←：日数を増やす・減らす`nd s：最低限の時間を 30 分増やす・減らす`nEnter：コピー　Esc：やめる")
}

OFT_ClampSlot(minutes) => Max(OFT_SLOT_STEP, Min(OFT_SLOT_MAX, minutes))

OFT_FormatSpan(minutes) {
    h := minutes // 60, m := Mod(minutes, 60)
    return (h ? h " 時間" : "") (h && m ? " " : "") (m ? m " 分" : "")
}

_OFT_OnKey(st, k) {
    global OFT_DAYS_MAX
    if (k.sc = 0x01 || k.sc = 0x3A) {                     ; Esc / Caps
        IHM_Finish(st, "end")
        return
    }
    switch k.name {
        case "down":
            st.start := OFT_NextBusinessDay(st.start, 1)
        case "up":
            prev := OFT_NextBusinessDay(st.start, -1)
            st.start := (prev < st.today) ? st.today : prev
        case "right":
            st.days := Min(OFT_DAYS_MAX, st.days + 1)
        case "left":
            st.days := Max(1, st.days - 1)
        case "d":
            st.minSlot := OFT_ClampSlot(st.minSlot + OFT_SLOT_STEP)
        case "s":
            st.minSlot := OFT_ClampSlot(st.minSlot - OFT_SLOT_STEP)
        case "enter", "numpadenter":
            IHM_Finish(st, "run")
            return
        default:
            return
    }
    _OFT_Tip(st)
}

; day から step 方向（1 / -1）に、土日でない日まで動かす。step が 0 なら day が土日のときだけ次の営業日へ
OFT_NextBusinessDay(day, step) {
    dir := step < 0 ? -1 : 1
    if step
        day := DateAdd(day, dir, "Days")
    while (FormatTime(day, "WDay") ~= "^[17]$")
        day := DateAdd(day, dir, "Days")
    return day
}

OFT_FormatDay(day) {
    static weekdays := ["日", "月", "火", "水", "木", "金", "土"]
    return FormatTime(day, "M/d") "(" weekdays[Integer(FormatTime(day, "WDay"))] ")"
}

; "H:mm" → 0:00 からの分
OFT_ParseTime(text, label) {
    if !RegExMatch(Trim(text), "^(\d{1,2}):(\d{2})$", &m) || Integer(m[1]) > 24 || Integer(m[2]) > 59
        throw Error(label " は H:mm の形で設定してください（今：" text "）。")
    return Integer(m[1]) * 60 + Integer(m[2])
}

OutlookFreeTime_BuildText(startDay, dayCount, minSlot, people := []) {
    global OFT_WORK_START, OFT_WORK_END, OFT_LUNCH_ENABLED, OFT_LUNCH_START, OFT_LUNCH_END
    global OFT_BUFFER
    workStart := OFT_ParseTime(OFT_WORK_START, "空き時間の範囲の始まり")
    workEnd := OFT_ParseTime(OFT_WORK_END, "空き時間の範囲の終わり")
    if (workStart >= workEnd || workEnd > 1440)
        throw Error("空き時間の範囲（" OFT_WORK_START "～" OFT_WORK_END "）が正しくありません。")
    lunch := ""
    if OFT_LUNCH_ENABLED {
        lunch := [OFT_ParseTime(OFT_LUNCH_START, "昼休みの始まり"), OFT_ParseTime(OFT_LUNCH_END, "昼休みの終わり")]
        if (lunch[1] >= lunch[2])
            throw Error("昼休み（" OFT_LUNCH_START "～" OFT_LUNCH_END "）が正しくありません。")
    }

    days := []
    day := OFT_NextBusinessDay(startDay, 0)
    while (days.Length < dayCount) {
        days.Push(day)
        day := OFT_NextBusinessDay(day, 1)
    }
    busy := OFT_GetBusyItems(days[1], DateAdd(days[days.Length], 1, "Days"))
    others := people.Length ? OFT_GetPeopleFreeBusy(people, days[1]) : []
    today := SubStr(A_Now, 1, 8)
    lines := []

    for day in days {
        segments := []
        for item in busy {
            startStamp := OFT_OleToStamp(item.start)
            endStamp := OFT_OleToStamp(item.end)
            startSecond := Integer(SubStr(startStamp, 13, 2))
            endSecond := Integer(SubStr(endStamp, 13, 2))
            if startSecond
                startStamp := DateAdd(startStamp, -startSecond, "Seconds")
            if endSecond
                endStamp := DateAdd(endStamp, 60 - endSecond, "Seconds")

            startMin := Max(0, DateDiff(startStamp, day, "Minutes") - OFT_BUFFER)
            endMin := Min(1440, DateDiff(endStamp, day, "Minutes") + OFT_BUFFER)
            if (endMin > startMin)
                segments.Push([startMin, endMin])
        }
        for fb in others
            OFT_PushFreeBusy(segments, fb, DateDiff(day, days[1], "Days"))
        if IsObject(lunch)
            segments.Push(lunch)
        OFT_SortSegments(segments)

        cursor := workStart
        if (SubStr(day, 1, 8) = today) {                   ; 当日は「今から 30 分後」を 30 分単位で切り上げた時刻から
            nowMin := Integer(A_Hour) * 60 + Integer(A_Min) + 30
            cursor := Max(cursor, Ceil(nowMin / 30) * 30)
        }

        free := []
        for segment in segments {
            gapEnd := Min(segment[1], workEnd)
            if (gapEnd - cursor >= minSlot)
                free.Push([cursor, gapEnd])
            cursor := Max(cursor, segment[2])
        }
        if (workEnd - cursor >= minSlot)
            free.Push([cursor, workEnd])

        if free.Length {
            parts := ""
            for slot in free
                parts .= (A_Index > 1 ? "、" : "") OFT_FormatMinute(slot[1]) "～" OFT_FormatMinute(slot[2])
            lines.Push(OFT_FormatDay(day) " " parts)
        }
    }

    output := ""
    for line in lines
        output .= (A_Index > 1 ? "`n" : "") line
    return output
}

OFT_GetBusyItems(rangeStart, rangeEnd) {
    global OFT_TENTATIVE_FREE
    try {
        outlook := ComObject("Outlook.Application")
        items := outlook.GetNamespace("MAPI").GetDefaultFolder(9).Items
        items.Sort("[Start]")
        items.IncludeRecurrences := true
    } catch as e {
        throw Error("Outlook の予定表を開けませんでした。クラシック Outlook が利用可能か確認してください。`n" e.Message)
    }

    primaryFilter := OFT_DateFilter(rangeStart, rangeEnd, "yyyy/MM/dd HH:mm")
    try {
        hits := items.Restrict(primaryFilter)
    } catch as firstError {
        fallbackFilter := OFT_DateFilter(rangeStart, rangeEnd, "MM/dd/yyyy hh:mm tt")
        try {
            hits := items.Restrict(fallbackFilter)
        } catch as secondError {
            throw Error("予定表の日付フィルターに失敗しました。`n"
                . "最初の書式: " firstError.Message "`n別書式: " secondError.Message)
        }
    }

    busy := []
    try {
        item := hits.GetFirst()
        while IsObject(item) {
            cancelled := (item.MeetingStatus = 5 || item.MeetingStatus = 7)
            status := item.BusyStatus                    ; 0=空き 1=仮 2=予定あり 3=外出中 4=他の場所で作業中
            if !cancelled && status != 0 && !(OFT_TENTATIVE_FREE && status = 1)
                busy.Push({start: item.Start, end: item.End})
            item := hits.GetNext()
        }
    } catch as e {
        throw Error("予定表の予定を読み取れませんでした。`n" e.Message)
    }
    return busy
}

; 関係者ごとの空き時間情報（firstDay の 0:00 から OFT_FB_STEP 分ごとに 1 文字。0=空き 1=仮 2=予定あり 3=外出中 4=他の場所で作業中）
OFT_GetPeopleFreeBusy(people, firstDay) {
    try {
        ns := ComObject("Outlook.Application").GetNamespace("MAPI")
    } catch as e {
        throw Error("Outlook を開けませんでした。クラシック Outlook が利用可能か確認してください。`n" e.Message)
    }
    try
        startArg := ComValue(7, Float(DateDiff(firstDay, "18991230000000", "Days")))
    catch
        startArg := FormatTime(firstDay, "yyyy/MM/dd")
    list := [], unresolved := ""
    for addr in people {
        recipient := ns.CreateRecipient(addr)
        try recipient.Resolve()
        if !recipient.Resolved {
            unresolved .= "`n" addr
            continue
        }
        try {
            list.Push(recipient.FreeBusy(startArg, OFT_FB_STEP, true))
        } catch as e {
            throw Error(addr " の空き時間情報を取得できませんでした。`n" e.Message)
        }
    }
    if (unresolved != "")
        throw Error("次のアドレスを Outlook で見つけられませんでした。" unresolved)
    return list
}

; 空き時間情報の dayIndex 日目の、予定のある区間を segments に足す。情報のない時間は予定ありとして扱う
OFT_PushFreeBusy(segments, fb, dayIndex) {
    global OFT_TENTATIVE_FREE, OFT_BUFFER
    perDay := 1440 // OFT_FB_STEP
    base := dayIndex * perDay
    runStart := -1
    loop perDay + 1 {
        i := A_Index - 1
        isBusy := false
        if (i < perDay) {
            ch := SubStr(fb, base + i + 1, 1)
            isBusy := (ch = "") || (ch != "0" && !(OFT_TENTATIVE_FREE && ch = "1"))
        }
        if (isBusy && runStart < 0)
            runStart := i
        else if (!isBusy && runStart >= 0) {
            segments.Push([Max(0, runStart * OFT_FB_STEP - OFT_BUFFER), Min(1440, i * OFT_FB_STEP + OFT_BUFFER)])
            runStart := -1
        }
    }
}

OFT_DateFilter(rangeStart, rangeEnd, dateFormat) {
    startText := FormatTime(rangeStart, dateFormat)
    endText := FormatTime(rangeEnd, dateFormat)
    return "[Start] < '" endText "' AND [End] > '" startText "'"
}

; COM の日時は、環境によって数値（OLE 日付）でなく文字列（"2026/12/02 9:00:00" や YYYYMMDDHHMISS）で返る
OFT_OleToStamp(value) {
    text := String(value)
    if RegExMatch(text, "^\d{14}$")
        return text
    if !IsNumber(value) {
        if !RegExMatch(text, "(\d{4})\D(\d{1,2})\D(\d{1,2})(?:\D+?(\d{1,2}):(\d{2})(?::(\d{2}))?)?", &m)
            throw Error("予定の日時を読み取れません: " text)
        hour := Integer("0" m[4])
        if (RegExMatch(text, "i)午後|PM") && hour < 12)
            hour += 12
        else if (RegExMatch(text, "i)午前|AM") && hour = 12)
            hour := 0
        return Format("{:04d}{:02d}{:02d}{:02d}{:02d}{:02d}", Integer(m[1]), Integer(m[2]), Integer(m[3])
            , hour, Integer("0" m[5]), Integer("0" m[6]))
    }
    days := Floor(value)
    seconds := Round((value - days) * 86400)
    return DateAdd(DateAdd("18991230000000", days, "Days"), seconds, "Seconds")
}

OFT_FormatMinute(value) {
    return (value // 60) ":" Format("{:02}", Mod(value, 60))
}

OFT_SortSegments(segments) {
    if (segments.Length < 2)
        return
    loop segments.Length - 1 {
        index := A_Index + 1
        current := segments[index]
        previous := index - 1
        while (previous >= 1 && segments[previous][1] > current[1]) {
            segments[previous + 1] := segments[previous]
            previous--
        }
        segments[previous + 1] := current
    }
}
