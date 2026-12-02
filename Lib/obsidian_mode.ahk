#Requires AutoHotkey v2.0
;==============================================================================
; obsidian_mode.ahk
; Obsidian 専用の機能（かな → f、クイックメニューの「アプリ特有機能」→ F から呼ぶ。Obsidian が前面のときだけ）
;   Obsidian_LinkHints()  … リンク選択のプラグイン（mrj-jump-to-link）を呼び、表示内のリンクにヒントを出す
;==============================================================================
#Include %A_LineFile%\..\text_input.ahk

OBSIDIAN_LINK_HOTKEY := "^j"                        ; リンク選択のプラグインに割り当てたホットキー

Obsidian_LinkHints() {
    Ime_AlnumCommit()                               ; ひらがなのままだと、ヒントの文字が IME に取られて選べない
    SendInput(OBSIDIAN_LINK_HOTKEY)
}
