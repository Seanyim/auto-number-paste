SelfTest() {
    Check(A_IconHidden, "daemon and workers start without a tray icon")
    root := RegExReplace(A_ScriptDir, "\\outputs$") "\work\test-" FormatTime(, "yyyyMMdd-HHmmss")
    DirCreate(root "\source\同名文件夹")
    DirCreate(root "\target\同名文件夹")
    FileAppend("incoming", root "\source\报告.txt")
    FileAppend("original", root "\target\报告.txt")
    FileAppend("numbered-original", root "\target\报告 (2).txt")
    FileAppend("nested-incoming", root "\source\同名文件夹\子文件.txt")
    FileAppend("nested-original", root "\target\同名文件夹\子文件.txt")
    FileAppend("no-extension", root "\source\LICENSE")
    FileAppend("multi-dot", root "\source\archive.tar.gz")
    FileAppend("old-multi-dot", root "\target\archive.tar.gz")
    FileAppend("old-no-extension", root "\target\LICENSE")
    TransferItems([root "\source\报告.txt", root "\source\同名文件夹",
        root "\source\LICENSE", root "\source\archive.tar.gz"], root "\target")
    TransferItems([root "\source\报告.txt"], root "\target")
    Check(FileRead(root "\target\报告.txt") = "original", "original preserved")
    Check(FileRead(root "\target\报告 (2).txt") = "numbered-original", "existing number preserved")
    Check(FileRead(root "\target\报告 (3).txt") = "incoming", "next available number used")
    Check(FileRead(root "\target\报告 (4).txt") = "incoming", "repeated copy increments number")
    Check(FileRead(root "\target\同名文件夹\子文件.txt") = "nested-original", "folder preserved")
    incoming := 0, renamedFolders := 0, multi := 0, noext := 0
    Loop Files root "\target\*", "FD" {
        if A_LoopFileName != "同名文件夹" && InStr(A_LoopFileAttrib, "D") {
            Check(FileRead(A_LoopFileFullPath "\子文件.txt") = "nested-incoming", "folder copied separately")
            renamedFolders++
        } else if !InStr(A_LoopFileAttrib, "D") {
            content := FileRead(A_LoopFileFullPath)
            if content = "incoming" {
                Check(A_LoopFileExt = "txt", "txt extension preserved")
                incoming++
            }
            if content = "multi-dot" {
                Check(A_LoopFileExt = "gz", "gz extension preserved")
                multi++
            }
            if content = "no-extension" {
                Check(A_LoopFileExt = "", "extensionless file preserved")
                noext++
            }
        }
    }
    Check(incoming = 2 && renamedFolders = 1 && multi = 1 && noext = 1, "all copies present")
    Check(FileRead(root "\source\报告.txt") = "incoming", "source preserved")
    Check(FileRead(root "\target\LICENSE (2)") = "no-extension", "extensionless numbering")
    DirCreate(root "\second-source")
    FileAppend("first-shared", root "\source\shared.bin")
    FileAppend("second-shared", root "\second-source\shared.bin")
    TransferItems([root "\source\shared.bin", root "\second-source\shared.bin"], root "\target")
    Check(FileRead(root "\target\shared.bin") = "first-shared", "nonconflicting name unchanged")
    Check(FileRead(root "\target\shared (2).bin") = "second-shared", "same batch collision numbered")
    try {
        TransferItems([root "\missing.txt"], root "\target")
        throw Error("Missing source was accepted")
    } catch as e {
        Check(InStr(e.Message, "Cannot access item"), "missing source fails explicitly")
    }
    TransferItems([root "\source\报告.txt"], root "\source", true)
    Check(FileRead(root "\source\报告.txt") = "incoming", "same-folder move is a no-op")
    FileAppend("PASS native copy: existing bytes, occupied numbers, repeated paste, folders, Unicode, extensions, missing source`n" root "`n", "*")
    if DllCall("IsClipboardFormatAvailable", "uint", 15) {
        currentFiles := ClipboardFiles(&currentMove, &currentSequence)
        FileAppend("Clipboard READ-ONLY count=" currentFiles.Length " mode=" (currentMove ? "MOVE" : "COPY") "`n", "*")
    }
    for hwnd in WinGetList("ahk_class CabinetWClass") {
        try FileAppend("Explorer HWND=" hwnd " active-path=" ExplorerFolder(hwnd) "`n", "*")
        catch as inspectError
            FileAppend("Explorer HWND=" hwnd " " inspectError.Message "`n", "*")
    }
}

Check(value, name) {
    if !value
        throw Error("SELF-TEST FAILED: " name)
}
