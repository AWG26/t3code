Dim shell
Set shell = CreateObject("WScript.Shell")
shell.Run "pwsh.exe -NonInteractive -ExecutionPolicy Bypass -File ""C:\t3worktree\greedo\.greedo\check-dependency-freshness.ps1""", 0, False
Set shell = Nothing
