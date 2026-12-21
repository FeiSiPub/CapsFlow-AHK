; UI 函数只在被调用时创建窗口，不注册热键。
IsDarkMode() {
    try return RegRead("HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme", 1) = 0
    catch
        return false
}

GetUiTheme() {
    dark := IsDarkMode()
    return Map(
        "Font", "Microsoft YaHei UI", "FontSize", 10, "Margin", 16,
        "Background", dark ? "202329" : "F4F6F9",
        "Surface", dark ? "292D34" : "FFFFFF",
        "Text", dark ? "E6E9EF" : "202733",
        "Muted", dark ? "ADB4C0" : "566172",
        "info", dark ? "79B8FF" : "175CD3",
        "success", dark ? "73D5AE" : "087443",
        "warning", dark ? "F0C674" : "8A5300",
        "error", dark ? "FF9494" : "B42318")
}

GetUiScale() {
    ; Gui 默认 DPI 缩放使用 A_ScreenDPI；显示器工作区为物理坐标。
    return A_ScreenDPI / 96
}

GetUiWorkArea(targetHwnd := 0) {
    if !targetHwnd
        targetHwnd := WinExist("A")
    chosen := 0
    bestOverlap := 0
    if targetHwnd {
        try {
            WinGetPos(&x, &y, &w, &h, targetHwnd)
            loop MonitorGetCount() {
                MonitorGet(A_Index, &left, &top, &right, &bottom)
                overlap := Max(0, Min(x + w, right) - Max(x, left))
                    * Max(0, Min(y + h, bottom) - Max(y, top))
                if overlap > bestOverlap {
                    bestOverlap := overlap
                    chosen := A_Index
                }
            }
        }
    }
    if !chosen {
        point := Buffer(8, 0)
        DllCall("GetCursorPos", "Ptr", point)
        x := NumGet(point, 0, "Int"), y := NumGet(point, 4, "Int")
        loop MonitorGetCount() {
            MonitorGet(A_Index, &left, &top, &right, &bottom)
            if x >= left && x < right && y >= top && y < bottom {
                chosen := A_Index
                break
            }
        }
    }
    if !chosen
        chosen := MonitorGetPrimary()
    MonitorGetWorkArea(chosen, &left, &top, &right, &bottom)
    return {Left: left, Top: top, Right: right, Bottom: bottom, Monitor: chosen}
}

GetUiWindowRect(guiObj) {
    rect := Buffer(16, 0)
    if !DllCall("GetWindowRect", "Ptr", guiObj.Hwnd, "Ptr", rect)
        throw Error("无法获取窗口位置")
    return {Left: NumGet(rect, 0, "Int"), Top: NumGet(rect, 4, "Int"),
        Width: NumGet(rect, 8, "Int") - NumGet(rect, 0, "Int"),
        Height: NumGet(rect, 12, "Int") - NumGet(rect, 4, "Int")}
}

GetUiPosition(width, height, area, alignment := "bottom-right", padding := 16) {
    maxX := Max(area.Left, area.Right - width - padding)
    maxY := Max(area.Top, area.Bottom - height - padding)
    minX := Min(area.Left + padding, maxX)
    minY := Min(area.Top + padding, maxY)
    x := alignment = "center" ? area.Left + (area.Right - area.Left - width) / 2 : maxX
    y := alignment = "center" ? area.Top + (area.Bottom - area.Top - height) / 2 : maxY
    return {X: Round(Min(Max(x, minX), maxX)), Y: Round(Min(Max(y, minY), maxY))}
}

PlaceUiWindow(guiObj, area, alignment := "bottom-right") {
    rect := GetUiWindowRect(guiObj)
    padding := Round(guiObj.MarginX * GetUiScale())
    maxW := Max(100, area.Right - area.Left - padding * 2)
    maxH := Max(100, area.Bottom - area.Top - padding * 2)
    if rect.Width > maxW || rect.Height > maxH {
        guiObj.Move(,, Min(rect.Width, maxW) / GetUiScale(), Min(rect.Height, maxH) / GetUiScale())
        rect := GetUiWindowRect(guiObj)
    }
    pos := GetUiPosition(rect.Width, rect.Height, area, alignment, padding)
    guiObj.Move(pos.X, pos.Y)
}

GetUiTextHeight(control, text, width) {
    ; 用实际控件字体测量换行高度，避免中文、长路径和 DPI 放大时裁切。
    dc := DllCall("GetDC", "Ptr", control.Hwnd, "Ptr")
    font := SendMessage(0x31, 0, 0,, control.Hwnd)
    oldFont := DllCall("SelectObject", "Ptr", dc, "Ptr", font, "Ptr")
    try {
        rect := Buffer(16, 0)
        NumPut("Int", Round(width * GetUiScale()), rect, 8)
        DllCall("DrawTextW", "Ptr", dc, "Str", text, "Int", -1, "Ptr", rect, "UInt", 0xC10)
        return Max(22, Ceil(NumGet(rect, 12, "Int") / GetUiScale()) + 6)
    } finally {
        DllCall("SelectObject", "Ptr", dc, "Ptr", oldFont)
        DllCall("ReleaseDC", "Ptr", control.Hwnd, "Ptr", dc)
    }
}

GetNotificationState() {
    static state := 0
    if IsObject(state) {
        try {
            if DllCall("IsWindow", "Ptr", state.Gui.Hwnd)
                return state
        }
        if IsObject(state.Timer)
            SetTimer(state.Timer, 0)
    }
    theme := GetUiTheme()
    guiObj := Gui("+AlwaysOnTop -Caption +Border +ToolWindow +E0x08000000", "CapsFlow 通知")
    guiObj.MarginX := guiObj.MarginY := theme["Margin"]
    guiObj.SetFont("s11 bold", theme["Font"])
    heading := guiObj.AddText("vNoticeTitle x16 y14 w328 h24 BackgroundTrans")
    guiObj.SetFont("s" . theme["FontSize"] . " norm", theme["Font"])
    body := guiObj.AddEdit("vNoticeMessage x16 y48 w328 h40 Multi ReadOnly -Tabstop -E0x200 -VScroll")
    guiObj.OnEvent("Close", (*) => HideNotification())
    state := {Gui: guiObj, Heading: heading, Body: body, Generation: 0, Timer: 0, Priority: 0}
    return state
}

HideNotification(generation := 0) {
    state := GetNotificationState()
    if generation && generation != state.Generation
        return
    if IsObject(state.Timer)
        SetTimer(state.Timer, 0)
    state.Timer := 0
    state.Priority := 0
    state.Gui.Hide()
    return true
}

ShowNotification(title, message, duration := 3000, type := "info", targetHwnd := 0) {
    if type != "info" && type != "success" && type != "warning" && type != "error"
        type := "info"
    state := GetNotificationState()
    priority := type = "error" ? 3 : type = "warning" ? 2 : 1
    ; 普通按键提示不覆盖仍在显示的警告或错误，也不延长其计时。
    if DllCall("IsWindowVisible", "Ptr", state.Gui.Hwnd) && state.Priority > priority
        return state.Gui
    state.Generation += 1
    if IsObject(state.Timer)
        SetTimer(state.Timer, 0)
    state.Priority := priority
    theme := GetUiTheme()
    area := GetUiWorkArea(targetHwnd)
    settings := GetUiSettings()
    margin := theme["Margin"]
    width := Max(180, Min(settings["NotificationWidth"], Floor((area.Right - area.Left) / GetUiScale()) - 36))
    maxHeight := Max(100, Min(settings["NotificationMaxHeight"], Floor((area.Bottom - area.Top) / GetUiScale()) - 36))
    state.Gui.BackColor := theme["Surface"]
    state.Heading.SetFont("c" . theme[theme.Has(type) ? type : "info"])
    state.Body.SetFont("c" . theme["Text"])
    state.Body.Opt("Background" . theme["Surface"])
    state.Heading.Text := title
    state.Body.Value := message
    contentW := width - margin * 2
    headingH := Min(60, GetUiTextHeight(state.Heading, title, contentW))
    bodyY := margin + headingH + 10
    measuredH := GetUiTextHeight(state.Body, message, contentW - 24)
    bodyH := Min(measuredH, Max(26, maxHeight - bodyY - margin))
    state.Heading.Move(margin, margin, contentW, headingH)
    state.Body.Move(margin, bodyY, contentW, bodyH)
    state.Body.Opt(measuredH > bodyH ? "+VScroll" : "-VScroll")
    state.Gui.Move(,, width, bodyY + bodyH + margin)
    PlaceUiWindow(state.Gui, area)
    state.Gui.Show("NA")
    state.Timer := HideNotification.Bind(state.Generation)
    SetTimer(state.Timer, -Max(1, Round(duration)))
    return state.Gui
}

ShowStartupNotification() {
    return ShowNotification("CapsFlow v" . GetCapsLockPlusVersion(), "已就绪 · CapsLock + 0 查看快捷键",
        GetUiSettings()["StartupDuration"], "success")
}

IntroSound(soundPath := "") {
    ; SoundPlay 播完后仍可能占用 WAV。用 PlaySoundW 异步播放并自动释放文件。
    if soundPath != "" && FileExist(soundPath)
        try DllCall("winmm\PlaySoundW", "Str", soundPath, "Ptr", 0, "UInt", 0x20003) ; SND_FILENAME | SND_NODEFAULT | SND_ASYNC
}

GetHelpText() {
    return "CapsLock + ~ 所在键：切换大小写锁定"
        . Chr(10) . "Alt + CapsLock + ~ 所在键：切换按键提示"
        . Chr(10) . "CapsLock + 0：显示帮助"
}

GetHelpWindowState() {
    static state := 0
    if IsObject(state) {
        try {
            if DllCall("IsWindow", "Ptr", state.Gui.Hwnd)
                return state
        }
    }
    theme := GetUiTheme()
    guiObj := Gui("+Resize +MinSize320x300", "CapsLock+ 快捷键帮助")
    guiObj.MarginX := guiObj.MarginY := theme["Margin"]
    guiObj.SetFont("s" . theme["FontSize"], theme["Font"])
    heading := guiObj.AddText("vHelpHeading x16 y16 w800 h26", "快捷键速查")
    heading.SetFont("s14 bold")
    description := guiObj.AddText("vHelpDescription x16 y46 w800 h20", "常用应用与导航优先；从左侧选择功能分类查看完整键位。")
    label := guiObj.AddText("vCategoryLabel x16 y72 w170 h20", "功能分类")
    category := guiObj.AddListBox("vHelpCategory x16 y94 w170 h470 Choose1",
        ["常用应用", "导航编辑", "系统控制", "Visual Studio", "VS 调试", "远程桌面", "Codex 增强", "代码片段", "全部"])
    list := guiObj.AddListView("vShortcutList x198 y94 w826 h376 -Multi NoSortHdr",
        ["快捷键", "功能", "作用范围", "说明"])
    details := guiObj.AddEdit("vShortcutDetails x198 y480 w826 h84 Multi ReadOnly -Tabstop -E0x200")
    footer := guiObj.AddText("vHelpFooter x16 y574 w1000 h22")
    state := {Gui: guiObj, Heading: heading, Description: description, CategoryLabel: label,
        Category: category, List: list, Details: details, Footer: footer, Shown: false}
    category.OnEvent("Change", UpdateHelpCategory)
    list.OnEvent("ItemSelect", UpdateHelpDetails)
    guiObj.OnEvent("Size", ResizeHelpWindow)
    guiObj.OnEvent("Close", HideHelpWindow)
    guiObj.OnEvent("Escape", HideHelpWindow)
    UpdateHelpCategory(category)
    return state
}

UpdateHelpCategory(control, *) {
    guiObj := control.Gui
    list := guiObj["ShortcutList"]
    selected := control.Text
    if guiObj.HasOwnProp("DisplayedCategory") && guiObj.DisplayedCategory = selected
        return
    list.Opt("-Redraw")
    try {
        list.Delete()
        for entry in GetShortcutCatalog() {
            if selected = "全部" || entry[1] = selected
                list.Add("", entry[2], entry[3], entry[4], entry[5])
        }
        roleName := (IsRemoteRole() ? "远程电脑" : "操作电脑") . (IsCurrentProcessUiAccess() ? " (UIAccess)" : "")
        guiObj["HelpFooter"].Text := selected . " · " . list.GetCount() . " 项    |    角色: " . roleName . "    |    CapsLock + 0 打开 · Esc 收起 · Tab 切换分类与列表"
        guiObj["ShortcutDetails"].Value := "选择一行查看完整说明。"
        if list.GetCount() {
            list.Modify(1, "Select Focus")
            UpdateHelpDetails(list, 1, true)
        }
        guiObj.DisplayedCategory := selected
    } finally {
        list.Opt("+Redraw")
    }
}

UpdateHelpDetails(list, row, selected) {
    if selected && row > 0 && list.GetNext() = row
        list.Gui["ShortcutDetails"].Value := list.GetText(row, 1) . "  ·  " . list.GetText(row, 2)
            . Chr(10) . list.GetText(row, 3) . "  ·  " . list.GetText(row, 4)
}

ResizeHelpWindow(guiObj, minMax, width, height) {
    if minMax = -1
        return
    margin := guiObj.MarginX
    innerW := Max(120, width - margin * 2)
    descriptionH := width < 620 ? 36 : 20
    descriptionY := margin + 30
    contentY := descriptionY + descriptionH + 8

    ; 计算左表（分类）与右表（快捷键）宽度分配
    categoryW := width < 560 ? 120 : Min(180, Max(130, Floor(innerW * 0.2)))
    gap := 12
    listX := margin + categoryW + gap
    listW := Max(80, innerW - categoryW - gap)

    detailsH := height < 440 ? 50 : 70
    footerH := 22
    detailsY := Max(contentY + 80, height - margin - footerH - 8 - detailsH)
    tableH := Max(50, detailsY - (contentY + 22) - 8)
    categoryH := detailsY + detailsH - contentY

    guiObj["HelpHeading"].Move(margin, margin, innerW, 26)
    guiObj["HelpDescription"].Move(margin, descriptionY, innerW, descriptionH)
    guiObj["CategoryLabel"].Move(margin, contentY, categoryW, 20)
    guiObj["HelpCategory"].Move(margin, contentY + 22, categoryW, Max(60, categoryH - 22))

    list := guiObj["ShortcutList"]
    list.Move(listX, contentY + 22, listW, tableH)
    usable := Max(100, listW - 24)
    list.ModifyCol(1, Floor(usable * 0.25))
    list.ModifyCol(2, Floor(usable * 0.23))
    list.ModifyCol(3, Floor(usable * 0.14))
    list.ModifyCol(4, Floor(usable * 0.38))

    guiObj["ShortcutDetails"].Move(listX, detailsY, listW, detailsH)
    guiObj["HelpFooter"].Move(margin, height - margin - footerH + 2, innerW, footerH)
}

HideHelpWindow(guiObj, *) {
    guiObj.Hide()
    return true
}

ShowHelpWindow(initialCategory := "") {
    state := GetHelpWindowState()
    theme := GetUiTheme()
    area := GetUiWorkArea()
    if initialCategory != "" && state.Category.Text != initialCategory {
        try {
            state.Category.Choose(initialCategory)
            UpdateHelpCategory(state.Category)
        }
    }
    state.Gui.BackColor := theme["Background"]
    state.Heading.SetFont("c" . theme["info"])
    state.Description.SetFont("c" . theme["Muted"])
    state.CategoryLabel.SetFont("c" . theme["Text"])
    state.Footer.SetFont("c" . theme["Muted"])
    for control in [state.Category, state.List, state.Details] {
        control.SetFont("c" . theme["Text"])
        control.Opt("Background" . theme["Surface"])
    }
    availableW := Floor((area.Right - area.Left) / GetUiScale()) - 48
    availableH := Floor((area.Bottom - area.Top) / GetUiScale()) - 72
    state.Gui.Opt("+MinSize" . Min(640, availableW) . "x" . Min(440, availableH))
    if !state.Shown {
        state.Gui.Show("Hide w" . Min(1040, availableW) . " h" . Min(660, availableH))
        state.Shown := true
    }
    if WinGetMinMax(state.Gui.Hwnd) = -1
        state.Gui.Restore()
    ; 先按普通窗口定位，再恢复最大化，避免 Move 改尺寸后仍保留最大化状态。
    maximized := WinGetMinMax(state.Gui.Hwnd) = 1
    if maximized
        state.Gui.Restore()
    PlaceUiWindow(state.Gui, area, "center")
    state.Gui.Show(maximized ? "Maximize" : "")
    state.Gui.GetClientPos(,, &width, &height)
    ResizeHelpWindow(state.Gui, 0, width, height)
    return state.Gui
}

ShowCodexHelpWindow() {
    return ShowHelpWindow("Codex 增强")
}

ShowKeyHint(keyName, keyFunction, duration := 2000) {
    global g_ShowKeyHints
    if g_ShowKeyHints
        ShowNotification("按键提示", keyName . " → " . keyFunction, duration, "info")
}

ShowDebugTooltip(text) {
    global g_ShowDebugTooltips
    if !g_ShowDebugTooltips
        return
    ToolTip(text,,, 1)
    SetTimer(RemoveDebugTooltip, -1500)
}

RemoveDebugTooltip() {
    ToolTip(,,, 1)
}

; ==============================================================================
; 远程桌面穿梭看板 (Scheme 3: Remote Desktop Switcher OSD)
; 支持 1~9 数字快速直达、Enter 激活、M 全部最小化、Esc 关闭
; ==============================================================================

GetRdpSwitcherState(createIfMissing := true) {
    static state := 0
    if IsObject(state) {
        try {
            if DllCall("IsWindow", "Ptr", state.Gui.Hwnd)
                return state
        }
    }
    if !createIfMissing
        return 0
    theme := GetUiTheme()
    guiObj := Gui("+AlwaysOnTop -MaximizeBox -MinimizeBox +Owner", "远程桌面穿梭看板")
    guiObj.MarginX := guiObj.MarginY := 16
    guiObj.SetFont("s" . theme["FontSize"], theme["Font"])

    heading := guiObj.AddText("vRdpHeading x16 y14 w680 h26", "远程桌面穿梭看板 (Remote Desktop Switcher)")
    heading.SetFont("s13 bold")

    description := guiObj.AddText("vRdpDesc x16 y44 w680 h22", "按 1~9 快速直达 · Enter 激活 · M 全部最小化 · Esc 关闭")

    list := guiObj.AddListView("vRdpList x16 y72 w680 h200 -Multi NoSortHdr", ["序号", "目标主机 / 机器", "窗体状态", "PID", "完整窗口标题"])

    btnActivate := guiObj.AddButton("vBtnActivate x16 y284 w110 h32 Default", "激活 (Enter)")
    btnMinAll := guiObj.AddButton("vBtnMinAll x136 y284 w130 h32", "全部最小化 (M)")
    btnNewRdp := guiObj.AddButton("vBtnNewRdp x276 y284 w130 h32", "新建连接 (mstsc)")
    btnClose := guiObj.AddButton("vBtnClose x586 y284 w110 h32", "关闭 (Esc)")

    state := {
        Gui: guiObj,
        Heading: heading,
        Description: description,
        List: list,
        BtnActivate: btnActivate,
        BtnMinAll: btnMinAll,
        BtnNewRdp: btnNewRdp,
        BtnClose: btnClose,
        Sessions: []
    }

    list.OnEvent("DoubleClick", (*) => OnRdpSwitcherActivate(state))
    btnActivate.OnEvent("Click", (*) => OnRdpSwitcherActivate(state))
    btnMinAll.OnEvent("Click", (*) => OnRdpSwitcherMinimizeAll(state))
    btnNewRdp.OnEvent("Click", (*) => OnRdpSwitcherNewConnection(state))
    btnClose.OnEvent("Click", (*) => state.Gui.Hide())
    guiObj.OnEvent("Escape", (*) => state.Gui.Hide())

    OnMessage(0x0100, OnRdpSwitcherKeyDown)

    return state
}

ActivateRdpSession(state, index, showCount := false) {
    if (index <= 0 || index > state.Sessions.Length)
        return false
    targetHwnd := state.Sessions[index].Hwnd
    host := state.Sessions[index].Host
    state.Gui.Hide()
    ActivateRemoteDesktop(targetHwnd)
    prefix := showCount ? "已直达 (" . index . "/" . state.Sessions.Length . "): " : "已切入: "
    ShowNotification("远程桌面", prefix . host, 1500, "success")
    return true
}

OnRdpSwitcherKeyDown(wParam, lParam, msg, hwnd) {
    state := GetRdpSwitcherState(false)
    if !IsObject(state) || !DllCall("IsWindowVisible", "Ptr", state.Gui.Hwnd) || !WinActive("ahk_id " . state.Gui.Hwnd)
        return

    ; 合并主键盘 1~9 (0x31~0x39) 与小键盘 1~9 (0x61~0x69)
    idx := (wParam >= 49 && wParam <= 57) ? (wParam - 48)
        : (wParam >= 97 && wParam <= 105) ? (wParam - 96) : 0
    if (idx > 0 && ActivateRdpSession(state, idx, true))
        return 0

    ; M 键 (0x4D) - 全部最小化
    if (wParam = 77) {
        OnRdpSwitcherMinimizeAll(state)
        return 0
    }
    ; Enter 键 (0x0D) - 激活选中项
    if (wParam = 13) {
        OnRdpSwitcherActivate(state)
        return 0
    }
    ; Esc 键 (0x1B) - 关闭
    if (wParam = 27) {
        state.Gui.Hide()
        return 0
    }
}

OnRdpSwitcherActivate(state) {
    row := state.List.GetNext()
    if !ActivateRdpSession(state, row, false)
        state.Gui.Hide()
}

OnRdpSwitcherMinimizeAll(state) {
    state.Gui.Hide()
    MinimizeAllRemoteDesktops()
}

OnRdpSwitcherNewConnection(state) {
    state.Gui.Hide()
    ShowNotification("远程桌面", "启动系统远程桌面连接 (mstsc)...", 2000, "info")
    Run("mstsc.exe")
}

ShowRemoteDesktopSwitcher() {
    sessions := GetRemoteDesktopSessions()
    if (sessions.Length = 0) {
        ShowNotification("远程桌面穿梭看板", "当前未运行任何远程桌面会话`n按 CapsLock + X 可启动系统 mstsc", 2500, "info")
        return
    }

    state := GetRdpSwitcherState()
    theme := GetUiTheme()

    state.Gui.BackColor := theme["Background"]
    state.Heading.SetFont("c" . theme["info"])
    state.Description.SetFont("c" . theme["Muted"])
    state.List.SetFont("c" . theme["Text"])
    state.List.Opt("Background" . theme["Surface"])
    for btn in [state.BtnActivate, state.BtnMinAll, state.BtnNewRdp, state.BtnClose] {
        btn.SetFont("c" . theme["Text"])
    }

    state.Sessions := sessions
    list := state.List
    list.Opt("-Redraw")
    try {
        list.Delete()
        for item in sessions {
            list.Add("", item.Index, item.Host, item.State, item.Pid, item.Title)
        }
        list.ModifyCol(1, 45)   ; 序号
        list.ModifyCol(2, 160)  ; 主机
        list.ModifyCol(3, 75)   ; 状态
        list.ModifyCol(4, 60)   ; PID
        list.ModifyCol(5, 320)  ; 完整标题

        limitNum := Min(sessions.Length, 9)
        state.Description.Text := "共 " . sessions.Length . " 台活跃机器 · 按 1~" . limitNum . " 直达 · Enter 激活 · M 最小化全部 · Esc 关闭"

        selectIndex := 1
        for i, item in sessions {
            if !item.IsActive {
                selectIndex := i
                break
            }
        }
        list.Modify(selectIndex, "Select Focus")
    } finally {
        list.Opt("+Redraw")
    }

    area := GetUiWorkArea()
    state.Gui.Show("Hide AutoSize")
    PlaceUiWindow(state.Gui, area, "center")
    state.Gui.Show()
    try WinActivate("ahk_id " . state.Gui.Hwnd)
}
