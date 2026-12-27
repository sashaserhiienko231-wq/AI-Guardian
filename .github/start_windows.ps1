# Starts a finished build the way a person does and closes it again.
param([string]$Package, [string]$Picture)
$ErrorActionPreference = "Stop"
$folder = "$env:RUNNER_TEMP\app"
Expand-Archive $Package $folder
$app = Start-Process "$folder\ai_guardian.exe" -PassThru
foreach ($i in 1..60) {
    Start-Sleep 1; $app.Refresh()
    if ($app.HasExited) { throw "The program ended with code $($app.ExitCode)." }
    if ($app.MainWindowHandle -ne 0) { break }
}
if ($app.MainWindowTitle -ne "AI Guardian") { throw "Window: '$($app.MainWindowTitle)'" }
Start-Sleep 10

# The window itself: a message of Windows may lie over it.
Add-Type -ReferencedAssemblies System.Drawing @'
using System;
using System.Drawing;
using System.Runtime.InteropServices;
public static class Window {
    struct Rect { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr window, out Rect rect);
    [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr window, IntPtr target, uint flags);
    public static void Save(IntPtr window, string file) {
        Rect rect;
        GetWindowRect(window, out rect);
        using (var image = new Bitmap(rect.Right - rect.Left, rect.Bottom - rect.Top)) {
            using (var graphics = Graphics.FromImage(image)) {
                var target = graphics.GetHdc();
                PrintWindow(window, target, 2); // 2: with the parts that the graphics card draws
                graphics.ReleaseHdc(target);
            }
            image.Save(file);
        }
    }
}
'@
New-Item -ItemType Directory -Force (Split-Path $Picture) | Out-Null
[Window]::Save($app.MainWindowHandle, "$PWD\$Picture")
$app.Refresh()
Write-Host "Memory: $([math]::Round($app.WorkingSet64 / 1MB)) MB"

$app.CloseMainWindow() | Out-Null
if (-not $app.WaitForExit(10000)) { throw "The program did not close." }
if ($app.ExitCode -ne 0) { throw "The program ended with code $($app.ExitCode)." }
Write-Host "Started and closed."
