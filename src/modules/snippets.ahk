#Requires AutoHotkey v2.0

;===============================================================================
; CapsFlow - AutoHotkey 快速输入与代码片段扩展模块 (modules/snippets.ahk)
; 职责：
; 1. 全局系统运维、时间戳与 GUID 原生热字串
; 2. Visual Studio (devenv.exe) 专属 AutoCAD .NET / ObjectARX / WPF 代码模板
; 3. AutoCAD (acad.exe) 专属控制台高频命令
; 4. 安全剪贴板还原与纯 Unicode 文本注入，杜绝中文输入法干扰与剪贴板污染
;===============================================================================

#HotIf ; 重置条件上下文

; -----------------------------------------------------------------------------
; 片段粘贴工具函数：多行走剪贴板暂存+原子恢复，单行走 Unicode 注入
; -----------------------------------------------------------------------------
PasteCodeSnippet(snippet, restoreDelay := 150) {
    if InStr(snippet, "`n") {
        savedClipboard := ClipboardAll()
        A_Clipboard := snippet
        if ClipWait(0.5) {
            SendInput("^v")
            SetTimer(() => (A_Clipboard := savedClipboard), -restoreDelay)
        } else {
            SendText(snippet)
        }
    } else {
        SendText(snippet)
    }
}

; -----------------------------------------------------------------------------
; 全局时间戳、GUID 与 CapsFlow 运维命令 (任意窗口有效)
; -----------------------------------------------------------------------------
:X:dts::SendText(FormatTime(, "yyyy-MM-dd HH:mm:ss"))
:X:dtiso::SendText(FormatTime(, "yyyy-MM-ddTHH:mm:sszzz"))
:X:guid::SendText(StrLower(SubStr(ComObject("Scriptlet.TypeLib").Guid, 2, 36)))

:X:cfchk::SendText("npm run check:autohotkey")
:X:cfdep::SendText("npm run deploy:autohotkey")
:X:cfdry::SendText("npm run deploy:autohotkey -- -DryRun")
:X:cftest::SendText("npm test")

; -----------------------------------------------------------------------------
; Visual Studio 专属：AutoCAD .NET API / ObjectARX / WPF / MVVM 高频代码段
; -----------------------------------------------------------------------------
#HotIf IsVisualStudioActive()

; --- AutoCAD .NET 事务 (Transaction) ---
:X:acadtr::
{
    snippet :=
    (
        'using (Transaction tr = db.TransactionManager.StartTransaction())`n'
        '{`n'
        '    BlockTable bt = tr.GetObject(db.BlockTableId, OpenMode.ForRead) as BlockTable;`n'
        '    BlockTableRecord btr = tr.GetObject(bt[BlockTableRecord.ModelSpace], OpenMode.ForWrite) as BlockTableRecord;`n'
        '    `n'
        '    tr.Commit();`n'
        '}'
    )
    PasteCodeSnippet(snippet)
}

; --- AutoCAD CommandMethod 声明 ---
:X:acadcmd::
{
    snippet :=
    (
        '[CommandMethod("MyGroup", "MyCommand", CommandFlags.Modal)]`n'
        'public void MyCommand()`n'
        '{`n'
        '    Document doc = Application.DocumentManager.MdiActiveDocument;`n'
        '    if (doc == null) return;`n'
        '    Editor ed = doc.Editor;`n'
        '}'
    )
    PasteCodeSnippet(snippet)
}

; --- AutoCAD 文档锁与 Editor ---
:X:acaded::SendText("Editor ed = Application.DocumentManager.MdiActiveDocument.Editor;")
:X:acadlock::
{
    snippet :=
    (
        'using (DocumentLock docLock = doc.LockDocument())`n'
        '{`n'
        '}'
    )
    PasteCodeSnippet(snippet)
}

; --- WPF MVVM 变更通知属性 (INotifyPropertyChanged) ---
:X:propn::
{
    snippet :=
    (
        'private string _title;`n'
        'public string Title`n'
        '{`n'
        '    get => _title;`n'
        '    set => SetProperty(ref _title, value);`n'
        '}'
    )
    PasteCodeSnippet(snippet)
}

; --- WPF RelayCommand 声明 ---
:X:relaycmd::
{
    snippet := 'public ICommand MyCommand => _myCommand ??= new RelayCommand(ExecuteMyCommand, CanExecuteMyCommand);'
    SendText(snippet)
}

; --- WPF 依赖属性 (DependencyProperty) ---
:X:propdp::
{
    snippet :=
    (
        'public static readonly DependencyProperty ValueProperty =`n'
        '    DependencyProperty.Register(nameof(Value), typeof(object), typeof(MyControl), new PropertyMetadata(null));'
    )
    PasteCodeSnippet(snippet)
}

; -----------------------------------------------------------------------------
; AutoCAD 运行时专属 (acad.exe 控制台命令)
; -----------------------------------------------------------------------------
#HotIf WinActive("ahk_exe acad.exe")

:X:nl::SendText("NETLOAD`n")
:X:rg::SendText("REGEN`n")

#HotIf ; 重置条件上下文
