# AutoNumberPaste

Windows 资源管理器同名文件粘贴自动编号。源码位于 `outputs/AutoNumberPaste.ahk`；自检位于 `work/self-test.ahk`。

本机运行目录使用 `%USERPROFILE%\CodexProjects\auto-number-paste`，解释器保留在 `outputs/runtime/AutoHotkey64.exe`，不纳入 Git。迁移脚本会从已校验的原应用复制解释器、运行自检，再更新现有 AutoNumberPaste 计划任务和控制快捷方式。账号、日志与复制队列仍保留在各机自己的 LocalAppData。

原始功能说明见 `outputs/README.md`。在 Windows 使用 `outputs/runtime/AutoHotkey64.exe /ErrorStdOut=UTF-8 outputs/AutoNumberPaste.ahk --self-test` 运行原生自检。
