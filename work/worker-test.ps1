$ErrorActionPreference = 'Stop'
$taskPath = Split-Path -Parent $PSScriptRoot
$fixture = Join-Path $PSScriptRoot ('worker-test-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
[void][IO.Directory]::CreateDirectory("$fixture\source")
[void][IO.Directory]::CreateDirectory("$fixture\target")
[IO.File]::WriteAllBytes("$fixture\source\binary.dat", [byte[]](0..255))
[IO.File]::WriteAllBytes("$fixture\target\binary.dat", [byte[]](255..0))
$originalHash = (Get-FileHash -LiteralPath "$fixture\target\binary.dat").Hash
$sourceHash = (Get-FileHash -LiteralPath "$fixture\source\binary.dat").Hash
$jobDir = Join-Path $env:LOCALAPPDATA 'AutoNumberPaste\jobs'
[void][IO.Directory]::CreateDirectory($jobDir)
$workers = 1..2 | ForEach-Object {
    $jobPath = Join-Path $jobDir (('{' + [Guid]::NewGuid().ToString() + '}') + '.txt')
    [IO.File]::WriteAllText($jobPath, "COPY`n0`n$fixture\target`n$fixture\source\binary.dat`n", [Text.UTF8Encoding]::new($true))
    Start-Process -FilePath "$taskPath\outputs\runtime\AutoHotkey64.exe" -ArgumentList @('/ErrorStdOut=UTF-8', ('"' + "$taskPath\outputs\AutoNumberPaste.ahk" + '"'), '--worker', ('"' + $jobPath + '"')) -WindowStyle Hidden -PassThru
}
foreach ($worker in $workers) {
    if (!$worker.WaitForExit(30000)) { throw 'Copy worker timed out' }
    if ($worker.ExitCode -ne 0) { throw "Copy worker failed: $($worker.ExitCode)" }
}
if ((Get-FileHash -LiteralPath "$fixture\target\binary.dat").Hash -ne $originalHash) { throw 'Original bytes changed' }
foreach ($name in @('binary (2).dat', 'binary (3).dat')) {
    if ((Get-FileHash -LiteralPath (Join-Path "$fixture\target" $name)).Hash -ne $sourceHash) { throw "Wrong copy bytes: $name" }
}
if ((Get-FileHash -LiteralPath "$fixture\source\binary.dat").Hash -ne $sourceHash) { throw 'Source bytes changed' }
'PASS two concurrent worker jobs: numeric suffixes and SHA256 verified; source and original unchanged'

[void][IO.Directory]::CreateDirectory("$fixture\move-source\nested")
[void][IO.Directory]::CreateDirectory("$fixture\target\nested")
[IO.File]::WriteAllBytes("$fixture\move-source\move.dat", [byte[]](0..255))
[IO.File]::WriteAllBytes("$fixture\target\move.dat", [byte[]](255..0))
[IO.File]::WriteAllBytes("$fixture\move-source\nested\child.bin", [byte[]](0..255))
[IO.File]::WriteAllBytes("$fixture\target\nested\child.bin", [byte[]](255..0))
[IO.File]::WriteAllBytes("$fixture\move-source\LICENSE", [byte[]](0..255))
[IO.File]::WriteAllBytes("$fixture\target\LICENSE", [byte[]](255..0))
$jobPath = Join-Path $jobDir (('{' + [Guid]::NewGuid().ToString() + '}') + '.txt')
[IO.File]::WriteAllText($jobPath, "MOVE`n0`n$fixture\target`n$fixture\move-source\move.dat`n$fixture\move-source\nested`n$fixture\move-source\LICENSE`n", [Text.UTF8Encoding]::new($true))
$moveWorker = Start-Process -FilePath "$taskPath\outputs\runtime\AutoHotkey64.exe" -ArgumentList @('/ErrorStdOut=UTF-8', ('"' + "$taskPath\outputs\AutoNumberPaste.ahk" + '"'), '--worker', ('"' + $jobPath + '"')) -WindowStyle Hidden -PassThru
if (!$moveWorker.WaitForExit(30000) -or $moveWorker.ExitCode -ne 0) { throw 'Move worker failed' }
foreach ($pair in @(@('move.dat','move (2).dat'), @('nested\child.bin','nested (2)\child.bin'), @('LICENSE','LICENSE (2)'))) {
    if ((Get-FileHash -LiteralPath (Join-Path "$fixture\target" $pair[0])).Hash -ne $originalHash) { throw 'Move overwrote original' }
    if ((Get-FileHash -LiteralPath (Join-Path "$fixture\target" $pair[1])).Hash -ne $sourceHash) { throw 'Moved bytes incorrect' }
}
if (@(Get-ChildItem -LiteralPath "$fixture\move-source" -Force).Count -ne 0) { throw 'Successful move left source items behind' }
if (Test-Path -LiteralPath $jobPath) { throw 'Completed move job was not cleaned up' }
'PASS move collision: file, folder, extensionless file numbered; SHA256 verified; originals preserved; sources moved'

[IO.File]::WriteAllBytes("$fixture\move-source\locked.bin", [byte[]](0..255))
[IO.File]::WriteAllBytes("$fixture\target\locked.bin", [byte[]](255..0))
$fileLock = [IO.File]::Open("$fixture\move-source\locked.bin", [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
try {
    $jobPath = Join-Path $jobDir (('{' + [Guid]::NewGuid().ToString() + '}') + '.txt')
    [IO.File]::WriteAllText($jobPath, "MOVE`n0`n$fixture\target`n$fixture\move-source\locked.bin`n", [Text.UTF8Encoding]::new($true))
    $failedWorker = Start-Process -FilePath "$taskPath\outputs\runtime\AutoHotkey64.exe" -ArgumentList @('/ErrorStdOut=UTF-8', ('"' + "$taskPath\outputs\AutoNumberPaste.ahk" + '"'), '--worker', ('"' + $jobPath + '"')) -WindowStyle Hidden -PassThru
    if (!$failedWorker.WaitForExit(15000)) { throw 'Failed move blocked on a dialog' }
    if ($failedWorker.ExitCode -eq 0) { throw 'Locked move incorrectly reported success' }
} finally { $fileLock.Dispose() }
if ((Get-FileHash -LiteralPath "$fixture\move-source\locked.bin").Hash -ne $sourceHash) { throw 'Failed move lost source data' }
if ((Get-FileHash -LiteralPath "$fixture\target\locked.bin").Hash -ne $originalHash) { throw 'Failed move changed original destination' }
'PASS failed locked-file move: nonzero exit, no blocking dialog, source and original destination unchanged'
$fixture
