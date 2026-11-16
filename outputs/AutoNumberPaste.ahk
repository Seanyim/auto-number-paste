#Requires AutoHotkey v2.0
#SingleInstance Off
#Warn All, StdOut
#NoTrayIcon

global StateDir := EnvGet("LOCALAPPDATA") "\AutoNumberPaste", Enabled := true
DirCreate(StateDir "\jobs")
if A_Args.Length && A_Args[1] = "--worker" {
    ExitApp(RunWorker(A_Args[2]))
}

RunWorker(job) {
    validJob := false
    queueMutex := 0, acquired := false
    try {
        SplitPath(job, &jobName, &jobDir)
        if jobDir != StateDir "\jobs" || !RegExMatch(jobName, "^\{[0-9A-Fa-f-]{36}\}\.txt$") || !FileExist(job)
            throw Error("Invalid copy job")
        validJob := true
        ; ponytail: serialize copies for stable numbering; parallelize only if needed.
        queueMutex := DllCall("CreateMutexW", "ptr", 0, "int", false,
            "str", "Local\AutoNumberPaste.CopyQueue", "ptr")
        if !queueMutex
            throw Error("Cannot create copy queue mutex")
        waitResult := DllCall("WaitForSingleObject", "ptr", queueMutex, "uint", 0xFFFFFFFF, "uint")
        if waitResult != 0 && waitResult != 0x80
            throw Error("Cannot acquire copy queue mutex")
        acquired := true
        lines := StrSplit(RTrim(FileRead(job, "UTF-8"), "`r`n"), "`n", "`r")
        mode := lines.RemoveAt(1)
        if mode != "COPY" && mode != "MOVE"
            throw Error("Invalid transfer mode")
        sequence := Integer(lines.RemoveAt(1))
        destination := lines.RemoveAt(1)
        if !lines.Length
            throw Error("Empty transfer job")
        TransferItems(lines, destination, mode = "MOVE")
        if mode = "MOVE"
            ClearMovedClipboard(sequence)
        Log(mode " OK items=" lines.Length " destination=" destination)
    } catch as e {
        Log("TRANSFER FAILED " e.Message)
        return 1
    } finally {
        if validJob && FileExist(job)
            try FileDelete(job)
        if acquired
            DllCall("ReleaseMutex", "ptr", queueMutex)
        if queueMutex
            DllCall("CloseHandle", "ptr", queueMutex)
    }
    return 0
}
if A_Args.Length && A_Args[1] = "--self-test" {
    #Include ..\work\self-test.ahk
    try SelfTest()
    catch as testError {
        FileAppend("FAIL " testError.Message " line=" testError.Line "`n", "*")
        ExitApp(1)
    }
    ExitApp()
}

if A_Args.Length && A_Args[1] = "--control" {
    controller := DllCall("FindWindowW", "str", "AutoHotkey", "str", "AutoNumberPaste.Controller", "ptr")
    if !controller {
        try {
            task := ScheduledTask()
            task.Enabled := true
            task.Run(0)
            Loop 50 {
                Sleep(100)
                controller := DllCall("FindWindowW", "str", "AutoHotkey", "str", "AutoNumberPaste.Controller", "ptr")
                if controller
                    break
            }
        } catch as controlError {
            Log("CONTROL FAILED " controlError.Message)
            ExitApp(1)
        }
    }
    if !controller
        ExitApp(1)
    PostMessage(0x8001, 0, 0, , controller)
    ExitApp()
}

global InstanceMutex := DllCall("CreateMutexW", "ptr", 0, "int", false,
    "str", "Local\AutoNumberPaste.CtrlV", "ptr")
if A_LastError = 183
    ExitApp()
Persistent()
OnExit(RecordExit)
OnError(RecordError)
A_IconTip := "自动编号粘贴：运行中"
A_TrayMenu.Delete()
A_TrayMenu.Add("暂停 / 恢复", Toggle)
A_TrayMenu.Add("打开日志", (*) => Run('notepad.exe "' StateDir '\activity.log"'))
A_TrayMenu.Add("退出", Quit)
WinSetTitle("AutoNumberPaste.Controller", A_ScriptHwnd)
OnMessage(0x8001, ShowControls)
if A_Args.Length && A_Args[1] = "--control"
    SetTimer(ShowControls, -100)
Log("START pid=" DllCall("GetCurrentProcessId", "uint"))

#HotIf ShouldIntercept()
$^v::PasteFiles()
#HotIf

ShouldIntercept() {
    global Enabled
    if !Enabled || !DllCall("IsClipboardFormatAvailable", "uint", 15)
        return false
    hwnd := WinExist("A")
    try {
        if WinGetProcessName(hwnd) != "explorer.exe"
            return false
        cls := WinGetClass(hwnd)
        info := Buffer(8 + 6 * A_PtrSize + 16, 0)
        NumPut("uint", info.Size, info)
        if !DllCall("GetGUIThreadInfo", "uint", 0, "ptr", info)
            return false
        focusHwnd := NumGet(info, 8 + A_PtrSize, "ptr")
        focus := focusHwnd ? WinGetClass(focusHwnd) : ""
        if cls != "CabinetWClass" && cls != "Progman" && cls != "WorkerW"
            return false
        ; Only the file view. Address/search/rename fields retain native paste.
        if focus && !RegExMatch(focus, "^(DirectUIHWND|SysListView32)")
            return false
        return true
    }
    return false
}

PasteFiles() {
    try {
        hwnd := WinExist("A")
        destination := ExplorerFolder(hwnd)
        sources := ClipboardFiles(&move, &sequence)
        if !sources.Length
            throw Error("Clipboard has no file paths")
        guid := Buffer(16), name := Buffer(78)
        DllCall("ole32\CoCreateGuid", "ptr", guid)
        DllCall("ole32\StringFromGUID2", "ptr", guid, "ptr", name, "int", 39)
        job := StateDir "\jobs\" StrGet(name) ".txt"
        data := (move ? "MOVE" : "COPY") "`n" sequence "`n" destination "`n"
        for source in sources
            data .= source "`n"
        FileAppend(data, job, "UTF-8")
        Run('"' A_AhkPath '" /ErrorStdOut=UTF-8 "' A_ScriptFullPath '" --worker "' job '"', , "Hide")
    } catch as e {
        Log("PASTE FAILED " e.Message)
        A_IconTip := "自动编号粘贴：失败，请查看日志"
    }
}

ExplorerFolder(hwnd) {
    cls := WinGetClass(hwnd)
    if cls = "Progman" || cls = "WorkerW"
        return A_Desktop
    activeTab := 0
    try activeTab := ControlGetHwnd("ShellTabWindowClass1", hwnd)
    matches := []
    for window in ComObject("Shell.Application").Windows {
        try {
            if window.HWND != hwnd
                continue
            ; Win11 tabs share the top-level HWND. Match the active Shell browser.
            if activeTab {
                browser := ComObjQuery(window, "{4C96BE40-915C-11CF-99D3-00AA004AE837}",
                    "{000214E2-0000-0000-C000-000000000046}")
                ComCall(3, browser, "ptr*", &tabHwnd := 0)
                if tabHwnd != activeTab
                    continue
            }
            path := window.Document.Folder.Self.Path
            if DirExist(path)
                matches.Push(path)
        }
    }
    if matches.Length != 1
        throw Error("Cannot identify a unique filesystem destination (virtual folders unsupported)")
    return matches[1]
}

ClipboardFiles(&move, &sequence) {
    if !DllCall("OpenClipboard", "ptr", A_ScriptHwnd)
        throw Error("Clipboard is busy; try Ctrl+V again")
    try {
        drop := DllCall("GetClipboardData", "uint", 15, "ptr")
        if !drop
            throw Error("No CF_HDROP clipboard data")
        move := false
        fmt := DllCall("RegisterClipboardFormatW", "str", "Preferred DropEffect", "uint")
        handle := DllCall("GetClipboardData", "uint", fmt, "ptr")
        if handle {
            ptr := DllCall("GlobalLock", "ptr", handle, "ptr")
            if !ptr
                throw Error("Cannot read clipboard drop effect")
            try move := !!(NumGet(ptr, "uint") & 2)
            finally DllCall("GlobalUnlock", "ptr", handle)
        }
        files := []
        count := DllCall("shell32\DragQueryFileW", "ptr", drop, "uint", 0xFFFFFFFF,
            "ptr", 0, "uint", 0, "uint")
        Loop count {
            size := DllCall("shell32\DragQueryFileW", "ptr", drop, "uint", A_Index - 1,
                "ptr", 0, "uint", 0, "uint")
            name := Buffer((size + 1) * 2)
            DllCall("shell32\DragQueryFileW", "ptr", drop, "uint", A_Index - 1,
                "ptr", name, "uint", size + 1)
            files.Push(StrGet(name))
        }
        sequence := DllCall("GetClipboardSequenceNumber", "uint")
        return files
    } finally DllCall("CloseClipboard")
}

ClearMovedClipboard(sequence) {
    if !DllCall("OpenClipboard", "ptr", A_ScriptHwnd)
        return
    try {
        ; Do not clear something the user copied while the move was running.
        if sequence && sequence = DllCall("GetClipboardSequenceNumber", "uint")
            DllCall("EmptyClipboard")
    } finally DllCall("CloseClipboard")
}

TransferItems(sources, destination, move := false) {
    operation := ComObject("{3AD05575-8857-4850-9277-11B85BDB8E09}",
        "{947AAB5F-0A5C-4C13-B4D6-4BF7836FC9F8}")
    ; ponytail: choose a number; Windows handles collision races and the actual copy.
    ; RENAMEONCOLLISION | PRESERVEFILEEXTENSIONS | NO_UI | EARLYFAILURE | ADDUNDORECORD.
    ComCall(5, operation, "uint", 0x2030061C)
    target := ShellItem(destination)
    used := Map()
    used.CaseSense := false
    queued := 0
    for source in sources {
        item := ShellItem(source)
        SplitPath(source, &name, , &extension, &stem)
        if move && source = RTrim(destination, "\") "\" name
            continue ; Moving into the current folder is already complete.
        if DirExist(source) || !stem
            stem := name, extension := ""
        candidate := name, suffixNumber := 2
        while FileExist(destination "\" candidate) || used.Has(candidate)
            candidate := stem " (" suffixNumber++ ")" (extension ? "." extension : "")
        used[candidate] := true
        ComCall(move ? 14 : 16, operation, "ptr", item, "ptr", target, "str", candidate, "ptr", 0)
        queued++
    }
    if !queued
        return
    ComCall(21, operation)
    ComCall(22, operation, "int*", &aborted := 0)
    if aborted
        throw Error("Windows aborted a transfer; earlier items may have completed")
}

ShellItem(path) {
    static iid := 0
    if !iid {
        iid := Buffer(16)
        DllCall("ole32\CLSIDFromString", "str", "{43826D1E-E718-42EE-BC55-A1E261C37BFE}", "ptr", iid)
    }
    hr := DllCall("shell32\SHCreateItemFromParsingName", "str", path, "ptr", 0,
        "ptr", iid, "ptr*", &item := 0, "int")
    if hr < 0
        throw Error("Cannot access item: " path " HRESULT=" Format("0x{:08X}", hr & 0xFFFFFFFF))
    return ComValue(13, item, 1)
}

Toggle(*) {
    global Enabled
    Enabled := !Enabled
    A_IconTip := "自动编号粘贴：" (Enabled ? "运行中" : "已暂停")
    A_TrayMenu.ToggleCheck("暂停 / 恢复")
    Log(Enabled ? "RESUME" : "PAUSE")
}

RecordExit(reason, code) {
    try Log("STOP reason=" reason " code=" code " pid=" DllCall("GetCurrentProcessId", "uint"))
    return 0
}

RecordError(err, mode) {
    try Log("UNHANDLED mode=" mode " line=" err.Line " " err.Message)
    ExitApp(1)
}

ScheduledTask() {
    scheduler := ComObject("Schedule.Service")
    scheduler.Connect()
    return scheduler.GetFolder("\").GetTask("AutoNumberPaste")
}

Quit(*) {
    try ScheduledTask().Enabled := false
    catch as err {
        Log("EXIT FAILED " err.Message)
        return
    }
    ExitApp()
}

ShowControls(*) {
    Log("CONTROL MENU hidden=" A_IconHidden)
    A_TrayMenu.Show()
}

Log(message) {
    FileAppend(FormatTime(, "yyyy-MM-dd HH:mm:ss") " " message "`n", StateDir "\activity.log", "UTF-8")
}
