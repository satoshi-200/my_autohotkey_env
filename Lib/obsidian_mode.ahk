#Requires AutoHotkey v2.0
;==============================================================================
; obsidian_mode.ahk
; Obsidian 専用の機能（かな → f、クイックメニューの「アプリ特有機能」→ F から呼ぶ。Obsidian が前面のときだけ）
;   Obsidian_LinkHints()  … リンク選択のプラグイン（mrj-jump-to-link）を呼び、表示内のリンクにヒントを出す
;==============================================================================
#Include %A_LineFile%\..\text_input.ahk
#Include %A_LineFile%\..\key_mode.ahk

OBSIDIAN_LINK_HOTKEY := "^j"                        ; リンク選択のプラグインに割り当てたホットキー
OBSIDIAN_LINK_DONE_MS := 600                        ; ラベルを打ち終えたとみなす、最後の入力からの時間（ラベルは 1〜2 文字）

; ヒントを出し、ラベルの文字をプラグインへ渡す。無変換を短押ししてから打つと Shift 付きで渡し、リンク先を別タブで開く
;   （Shift を押しながら打つ操作の代わり。Vimium C 風ヒントの「無変換 → Ctrl+クリック」と同じ）
Obsidian_LinkHints() {
    Ime_AlnumCommit()                               ; ひらがなのままだと、ヒントの文字が IME に取られて選べない
    SendInput(OBSIDIAN_LINK_HOTKEY)
    st := {newTab: false}
    IHM_Run(st, {message: _ObsidianLink_Message, onKey: _ObsidianLink_OnKey, onThumbTap: _ObsidianLink_ThumbTap
        , onStart: _ObsidianLink_Tip, tip: "corner"})
}

_ObsidianLink_Message(st) {
    return (st.result = "done" || st.result = "cancel") ? "" : "❌ [Obsidian ヒント] " (st.result = "timeout" ? "タイムアウト" : "取得に失敗")
}

_ObsidianLink_Tip(st) {
    IHM_Tip(st, "🎯 [Obsidian ヒント] " (st.newTab ? "別タブで開く" : "ラベルを打つ"), "無変換：別タブで開く（もう一度で戻す）　Esc：キャンセル")
}

_ObsidianLink_ThumbTap(st, sc) {
    if (sc != 0x7B)
        return
    st.newTab := !st.newTab
    _ObsidianLink_Tip(st)
}

_ObsidianLink_OnKey(st, k) {
    if (k.sc = 0x01 || (k.sc = 0x3A && st.held.Has(0x39))) {   ; Esc・Space+Caps：プラグインのヒントも閉じる
        SendInput("{Esc}")
        IHM_Finish(st, "cancel")
        return
    }
    if (StrLen(k.name) != 1 || !RegExMatch(k.name, "^[a-z]$"))
        return
    SendInput((st.newTab ? "+" : "") k.name)
    if !st.HasProp("done")
        st.done := IHM_Finish.Bind(st, "done")
    SetTimer(st.done, -OBSIDIAN_LINK_DONE_MS)       ; 打つたびに数え直す
}

