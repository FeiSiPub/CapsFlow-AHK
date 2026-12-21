#HotIf

#HotIf IsCapsLockLayerActive() && IsVisualStudioActive()

    *[::
    {
        MarkCapsLockCombo()
        ShowKeyHint("CapsLock + [", "光标到上一个位置")
        Send("^-")   ; 让光标移到先前位置 Ctrl+-)
    }
    *]::
    {
        MarkCapsLockCombo()
        ShowKeyHint("CapsLock + ]", "光标到下一个位置")
        Send("^{+}")    ;让光标移到下一个位置 Ctrl+ +)
    }

    *F::
    {
        MarkCapsLockCombo()
        if !GetKeyState("Alt", "P")
        {
            ShowKeyHint("CapsLock + F", "格式化代码 (Format)")
            Send("^e^f")      ;Ctrl+E Ctrl+F  格式化代码Format
        }
        else
        {
            ShowKeyHint("Alt + CapsLock + F", "文档结构 (File Structure)")
            Send("^!f")   ;Ctrl+Alt+F 文档结构
        }
    }

    *U::
    {
        MarkCapsLockCombo()
        ShowKeyHint("CapsLock + U", "包围代码 (Surround With)")
        Send("^e^u")      ;Ctrl+E Ctrl+U  将代码包起来,Surround With
    }

    *g::
    {
        MarkCapsLockCombo()
        if !GetKeyState("Alt", "P")
        {
            ShowKeyHint("CapsLock + G", "切换大纲展开/折叠")
            Send("^m^m")  ;切换大纲显示展开 Ctrl+M Ctrl+M
        }
        else
        {
            ShowKeyHint("Alt + CapsLock + G", "折叠到定义")
            Send("^m^o")   ;折叠到定义 Ctrl M Ctrl O
        }
    }

    *y::
    {
        MarkCapsLockCombo()
        ShowKeyHint("CapsLock + Y", "更改签名 (Change Signature)")
        Send("^r^s")        ;Ctrl+R Ctrl+S 更改签名 助记:歪了(y)要修正一下
    }
    *r::
    {
        MarkCapsLockCombo()
        ShowKeyHint("CapsLock + R", "重命名 (Rename)")
        Send("^r^r")        ;Ctrl+R Ctrl+R 重命名 (方法\文件都可以)
    }

    *c:: ;注记: 查找拼音Cha
    {
        MarkCapsLockCombo()
        if !GetKeyState("Alt", "P")
        {
            ShowKeyHint("CapsLock + C", "查找当前文档")
            Send("!\")     ;Alt+\ 查找当前文档
        }
        else
        {
            ShowKeyHint("Alt + CapsLock + C", "查找所有文件 (Everywhere)")
            Send("^t")  ;Ctrl+t  查找所有Everywhere
        }
    }

    *w::
    {
        MarkCapsLockCombo()
        if !GetKeyState("Alt", "P")
        {
            ShowKeyHint("CapsLock + W", "块注释/取消块注释")
            Send("^+/")  ;块注释
        }
        else
        {
            ShowKeyHint("Alt + CapsLock + W", "行注释/取消行注释")
            Send("^!/")   ;行注释
        }
    }

    *s::
    {
        MarkCapsLockCombo()
        if !GetKeyState("Alt", "P")
        {
            ShowKeyHint("CapsLock + S", "跳转到上次编辑位置")
            Send("^+{Backspace}")      ;切换到 Ctrl+Shift+Backspace  上一次编辑的地方
        }
        else
        {
            ShowKeyHint("Alt + CapsLock + S", "ReSharper最近编辑")
            Send("^+,")     ;Ctrl+Shift+,     Recharper最近编辑
        }
    }

    *v::
    {
        MarkCapsLockCombo()
        if !GetKeyState("Alt", "P")      ;FindReference查找引用
        {
            ShowKeyHint("CapsLock + V", "查找引用 (Find References)")
            Send("+{F12}")    ;Shift+F12
        }
        else
        {
            ShowKeyHint("Alt + CapsLock + V", "高级查找引用")
            Send("^!+{F12}")     ;Ctrl+Alt+Shift+F12
        }
    }

    *h::
    {
        MarkCapsLockCombo()
        if !GetKeyState("Alt", "P")
        {
            ShowKeyHint("CapsLock + H", "高亮显示 (Highlight)")
            Send("+!{F11}")     ;Shift+Alt+F11  高代显示
        }
        else
        {
            ShowKeyHint("Alt + CapsLock + H", "ReSharper高级功能")
            Send("^!+c")   ; ReSharper Ctrl+Alt+Shift+C
            ShowNotification("ReSharper", "Ctrl+Alt+Shift+C 已触发", 1000, "info")
        }
    }

    */::  ;
    {
        MarkCapsLockCombo()
        ShowKeyHint("CapsLock + /", "编辑器命令 (Ctrl+E)")
        Send("^e")
        Send("c")
    }

    *\::   ;CopilotChat
    {
        MarkCapsLockCombo()
        ShowKeyHint("CapsLock + \\", "Copilot Chat")
        Send("^\")
        Send("^c")
    }


*Z::   ;Peek Declaration / ReSharper
{
    MarkCapsLockCombo()
    if !GetKeyState("Alt", "P")
    {
        ShowKeyHint("CapsLock + Z", "速览定义 (Peek Definition)")
        Send("!{F12}")  ; Alt + F12：速览定义。在当前窗口弹出小窗查看定义，无需离开当前代码。
    }
    else
    {
        ShowKeyHint("Alt + CapsLock + Z", "ReSharper速览声明")
        ;ReSharper Peek Declaration Ctrl+Shift+Q 速览声明
        Send("^!+Q")
     }
}


    ;-------------------------------------------
    *F2::
    {
        MarkCapsLockCombo()
        ShowKeyHint("CapsLock + F2", "编译并重新附加到进程")
        Send("^b")  ;VS2019编译当前项目   Ctrl+B
        Sleep(1500)
        Send("+!P")  ;ShiftAltP  重新附加到进程   附加到进程
    }

    *F3::
    {
        MarkCapsLockCombo()
        ShowKeyHint("CapsLock + F3", "附加到进程")
        Send("^!p")   ;Ctrl Alt P   附加到进程
    }

    ;-------------------------------------------


    *1::
    {
        MarkCapsLockCombo()
        ShowKeyHint("CapsLock + 1", "编译当前项目 (Build)")
        Send("^b")  ;VS2019编译当前项目
    }
    *2::
    {
        MarkCapsLockCombo()
        ShowKeyHint("CapsLock + 2", "应用代码更改 (Apply Changes)")
        Send("!{F10}") ; 应用代码更改
    }

    *3::
    {
        MarkCapsLockCombo()
        ShowKeyHint("CapsLock + 3", "Git更改窗口")
        Send("^!+G")  ;Ctrl Alt Shift G 定位到GitChange窗口 ;需要在VS中手工配置 Team.Git.GoToGitChanges
    }
    *4::
    {
        MarkCapsLockCombo()
        ShowKeyHint("CapsLock + 4", "定位到解决方案资源管理器")
        Send("+!l")  ;Shift Alt L 定位到解决方案+选中当前文档
    }
    *5::
    {
        MarkCapsLockCombo()
        ShowKeyHint("CapsLock + 5", "快速搜索解决方案")
        Send("^;")   ;Ctrl+; 定位到解决方案
    }

    *6::                   ; File Structure 文件结构
    {
        MarkCapsLockCombo()
        ShowKeyHint("CapsLock + 6", "文件结构 (File Structure)")
        Send("^!f")                  ; Ctrl+Alt+F - ReSharper File Structure
    }

    *7::                   ; Unit Test Explorer
    {
        MarkCapsLockCombo()
        ShowKeyHint("CapsLock + 7", "单元测试资源管理器")
        Send("^!u")                  ; Ctrl+Alt+U - Unit Test Explorer
    }

    *8::                   ; To-do Explorer
    {
        MarkCapsLockCombo()
        ShowKeyHint("CapsLock + 8", "待办事项资源管理器")
        Send("^!d")                  ; Ctrl+Alt+D - To-do Explorer
    }

    *9::                   ; Breakpoint Window
    {
        MarkCapsLockCombo()
        ShowKeyHint("CapsLock + 9", "断点窗口")
        Send("^!{F9}")               ; Ctrl+Alt+F9 - Breakpoint Window (F9需要大括号)
    }
#HotIf

#HotIf IsCapsLockLayerActive() && IsVisualStudioActive()
*q::
{
    RunCapsLockAction("q", ToggleFullScreen)
}

#HotIf IsCapsLockLayerActive() && IsVisualStudioActive()
*b::
{
    RunCapsLockAction("b", ShowBreakpoints)
    ShowBreakpoints() {
        ShowKeyHint("CapsLock + B", "VS断点窗口")
        Send("^!b")
    }
}

IsVisualStudioDebugging() {
    ; 先确认前台进程，再检查窗口标题中的调试状态。
    if IsVisualStudioActive() {
        active_title := WinGetTitle("A")
        if (RegExMatch(active_title, "\(Debugging\)|\(正在运行\)")) {
            return true ; 是 VS 调试窗口
        }
    }
    return false ; 不是 VS 调试窗口
}

#HotIf IsCapsLockLayerActive() && IsVisualStudioDebugging()

    ; --- 调试控制热键 ---
    ; Ctrl + CapsLock + F4: 停止调试
    *F4::
    {
        MarkCapsLockCombo()
        if IsOnlyCtrlPressed()
        {
            ShowKeyHint("Ctrl + CapsLock + F4", "停止调试")
            ShowDebugTooltip("Stop Debugging (Shift+F5)")
            Send("+{F5}")
        }
        KeyWait("F4")
    }

    *F1:: ; 切换调试 Tooltip 的显示状态
    {
        MarkCapsLockCombo()
        ShowKeyHint("CapsLock + F1", "切换调试提示开关")
        global g_ShowDebugTooltips
        g_ShowDebugTooltips := !g_ShowDebugTooltips
        If (g_ShowDebugTooltips)
            ToolTip("Debug Tooltips: ON",,, 1)
        Else
            ToolTip("Debug Tooltips: OFF",,, 1)
        SetTimer(RemoveDebugTooltip, -1500) ; 1.5秒后移除状态提示
    }

#HotIf IsVisualStudioDebugging()

	;; --- 鼠标调试热键 ---
	;; 鼠标中键长按设置下一条语句，短按保留中键点击。
    ; 长按鼠标中键: 设置下一条语句 (Ctrl+Shift+F10)
    ; 单击鼠标中键: 原生中键点击
	MButton:: ;鼠标中键
	{
		kDown := A_TickCount
		KeyWait(A_ThisHotkey)
		; [安全检查] 再次确认当前窗口是否仍为 VS 调试窗口, 防止切换窗口后误操作
		If IsVisualStudioDebugging() ; 使用函数进行检查
        {
            If ((A_TickCount-kDown)>400) ; 通过按键时长区分长按和单击
            {
                ShowDebugTooltip("Set Next Statement")
                SendInput("{LButton}^+{F10}")
            }
            Else
            {
                SendInput("{MButton}")
            }
        }
        Else
        {
            ; 如果窗口已切换, 则发送原始的鼠标中键点击, 避免影响其他程序
            SendInput("{" A_ThisHotkey "}")
        }
	}

	;; Hold Mouse4 to run to line (鼠标侧键1，通常是后退键)
    ; 长按鼠标侧键1: 运行到光标处 (类似F5到断点)
    ; 单击鼠标侧键1: 单步跳过 (F10)
	XButton1:: ;左键 (通常指鼠标侧键1)
	{
		kDown := A_TickCount
		KeyWait(A_ThisHotkey)
		; [安全检查] 再次确认当前窗口是否仍为 VS 调试窗口，防止误操作
		If IsVisualStudioDebugging() ; 使用函数进行检查
        {
            If ((A_TickCount-kDown)>400) ; 区分长按和单击
            {
                ShowDebugTooltip("Run to Cursor (Ctrl+F10)")
                SendInput("{LButton}^{F10}") ; 原生指令：点击行并运行到光标




            }
            Else
            {
                ShowDebugTooltip("Step Over (F10)")
                SendInput("{F10}")         ; 单步跳过
            }
        }
        Else
        {
            ; 如果窗口已切换，则发送原始的 XButton1 点击
            SendInput("{" A_ThisHotkey "}")
        }
	}

	;; Step Into / Continue (鼠标侧键2，通常是前进键)
    ; 单击鼠标侧键2: 单步进入 (F11)
    ; 长按鼠标侧键2: 继续调试 (F5)
	XButton2:: ;右键? (通常指鼠标侧键2)
    {
        kDown := A_TickCount
        KeyWait(A_ThisHotkey)
        ; [安全检查] 再次确认当前窗口是否仍为 VS 调试窗口，防止误操作
        If IsVisualStudioDebugging() ; 使用函数进行检查
        {
            If ((A_TickCount-kDown)>400) ; 区分长按和单击
            {
                ShowDebugTooltip("Continue (F5)")
                SendInput("{F5}") ; 长按时继续调试
            }
            Else
            {
                ShowDebugTooltip("Step Into (F11)")
                SendInput("{F11}") ; 单击时单步进入
            }
        }
        Else
            SendInput("{" A_ThisHotkey "}")
    }

	;; Call Stack Navigation (调用堆栈导航)
    ; Ctrl + 鼠标侧键1: 在调用堆栈中向下移动 (模拟 Alt+Ctrl+C, Down, Enter)
	^XButton1:: ; Ctrl+左键 (Ctrl + 鼠标侧键1)
    {
        ; [安全检查] 再次确认当前窗口是否仍为 VS 调试窗口，防止误操作
        If IsVisualStudioDebugging() ; 使用函数进行检查
        {
            ShowDebugTooltip("Call Stack Down")
            SendInput("!^c{Down}{Enter}")
        }
        Else
            SendInput("{Blind}{XButton1}")  ; 保留物理 Ctrl，原样放行 Ctrl + 侧键 1
    }

    ; Ctrl + 鼠标侧键2: 在调用堆栈中向上移动 (模拟 Alt+Ctrl+C, Up, Enter)
	^XButton2:: ; Ctrl+右键 (Ctrl + 鼠标侧键2)
    {
        ; [安全检查] 再次确认当前窗口是否仍为 VS 调试窗口，防止误操作
        If IsVisualStudioDebugging() ; 使用函数进行检查
        {
            ShowDebugTooltip("Call Stack Up")
            SendInput("!^c{Up}{Enter}")
        }
        Else
            SendInput("{Blind}{XButton2}")  ; 保留物理 Ctrl，原样放行 Ctrl + 侧键 2
    }

#HotIf
