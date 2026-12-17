; CapsFlow · Windows CapsLock 增强与远程桌面协同
#Requires AutoHotkey v2.0
#WinActivateForce
#SingleInstance Force
; 低于 Windows LowLevelHooksTimeout (~300ms)，防止前台无响应窗口拖慢 #HotIf 导致系统静默摘除键盘钩子。
#HotIfTimeout 100

#Include "%A_ScriptDir%\config.ahk"
#Include "%A_ScriptDir%\modules\core.ahk"
#Include "%A_ScriptDir%\modules\shortcut-catalog.ahk"
#Include "%A_ScriptDir%\modules\ui.ahk"
#Include "%A_ScriptDir%\modules\applications.ahk"
; 条件热键按定义顺序匹配，应用专属变体优先于通用 Caps 层。
#Include "%A_ScriptDir%\modules\visual-studio.ahk"
#Include "%A_ScriptDir%\modules\codex.ahk"
#Include "%A_ScriptDir%\modules\common-hotkeys.ahk"
#Include "%A_ScriptDir%\modules\snippets.ahk"
#Include "%A_ScriptDir%\modules\session.ahk"

#HotIf
#Include *i %A_ScriptDir%\local.ahk

InitializeCapsLockPlus()
