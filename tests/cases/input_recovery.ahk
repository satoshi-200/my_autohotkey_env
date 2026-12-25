#Requires AutoHotkey v2.0
#Include ..\harness.ahk
#Include ..\..\Lib\key_mode.ahk

FailMode(*) {
    throw Error("test failure")
}

for phase in ["onEnd", "message"] {
    opts := {onStart: (st) => IHM_Finish(st, "cancel"), message: (st) => ""}
    opts.%phase% := FailMode
    st := {}
    caught := ""
    try IHM_Run(st, opts)
    catch as e
        caught := e.Message
    T_Expect(phase " の例外を呼び出し元に返す", caught, "test failure")
    T_Expect(phase " の例外後に入力待ちを解除", IH_waiting || st.hook.InProgress, false)
}

; キーは送らず、実際の入力も止めない。通知は Wait とは別のスレッドで呼ぶ。
NotifyKey(st) {
    st.hook.KeyOpt("{All}", "-NS+V")
    SetTimer(() => st.hook.OnKeyDown.Call(st.hook, 0x41, 0x1E), -30)
}
st := {}
IHM_Run(st, {onStart: NotifyKey, onKey: FailMode, layers: false, message: (st) => "", idleSec: 1})
T_Expect("キー処理の例外で終了し、理由を残す", st.result ":" st.err, "error:test failure")
T_Expect("キー処理の例外後に入力待ちを解除", IH_waiting || st.hook.InProgress, false)

; 無操作タイマーより先に上限で終了すること。
INPUT_MAX_MS := 100
st := {}
IHM_Run(st, {onStart: (st) => st.hook.KeyOpt("{All}", "-NS+V"), message: (st) => "", idleSec: 1})
T_Expect("無操作タイマーに頼らず終了", st.hook.EndReason, "Timeout")
T_Expect("時間切れ後に入力待ちを解除", IH_waiting || st.hook.InProgress, false)
T_End()
