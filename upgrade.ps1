# Install the published 2.0.0 with its real setup window, then the new build over it.
param([string]$old,[string]$new,[string]$exe)
Add-Type @'
using System;using System.Runtime.InteropServices;
public class W{[DllImport("user32.dll",CharSet=CharSet.Unicode)]public static extern IntPtr FindWindow(string c,string t);
[DllImport("user32.dll")]public static extern bool PostMessage(IntPtr h,uint m,IntPtr w,IntPtr l);
[DllImport("user32.dll")]public static extern uint GetWindowThreadProcessId(IntPtr h,out uint p);}
'@
$app="$env:LOCALAPPDATA\QuickShot\QuickShot.exe"
function Setup($file){
  $p=Start-Process $file -PassThru; Start-Sleep 3; $p.Refresh()
  if($p.MainWindowHandle -eq 0){throw "no setup window"}
  [void][W]::PostMessage($p.MainWindowHandle,0x111,[IntPtr]1,[IntPtr]0)
  if(-not $p.WaitForExit(60000)){throw "setup did not finish: $($p.MainWindowTitle)"}
  Start-Sleep 2; $running=Get-Process QuickShot -ErrorAction SilentlyContinue
  Write-Output "running after setup: $($running.Count) version $((Get-Item $app).VersionInfo.FileVersion)"
  $running|Stop-Process; Start-Sleep 1
}
Setup $old; Setup $new
$same=(Get-FileHash $app).Hash -eq (Get-FileHash $exe).Hash
$count=@(Get-ChildItem HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall,HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall|Get-ItemProperty|Where-Object DisplayName -eq QuickShot)
$count|ForEach-Object{Write-Output "registered $($_.DisplayVersion)"}
$r=if($same){"PASS"}else{"FAIL"}; Write-Output "$r The upgrade over 2.0.0 installs the new program"
$r2=if($count.Count -eq 1){"PASS"}else{"FAIL"}; Write-Output "$r2 One QuickShot is registered"
if(-not $same -or $count.Count -ne 1){exit 1}
