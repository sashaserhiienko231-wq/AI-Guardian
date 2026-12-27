# Starts a finished build the way a person does and closes it again.
param([string]$Package, [string]$Picture)
$ErrorActionPreference = "Stop"
$folder = "$env:RUNNER_TEMP\app"
Expand-Archive $Package $folder

function Open-Program {
    $app = Start-Process "$folder\ai_guardian.exe" -PassThru
    foreach ($i in 1..60) {
        Start-Sleep 1; $app.Refresh()
        if ($app.HasExited) { throw "The program ended with code $($app.ExitCode)." }
        if ($app.MainWindowHandle -ne 0) { break }
    }
    if ($app.MainWindowTitle -ne "AI Guardian") { throw "Window: '$($app.MainWindowTitle)'" }
    $app
}

function Close-Program($app) {
    $app.CloseMainWindow() | Out-Null
    if (-not $app.WaitForExit(10000)) { throw "The program did not close." }
    if ($app.ExitCode -ne 0) { throw "The program ended with code $($app.ExitCode)." }
}

$app = Open-Program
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
    [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr window, int x, int y, int width, int height, bool draw);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr window, int command);
    [DllImport("user32.dll")] public static extern bool IsZoomed(IntPtr window);
    public static string Place(IntPtr window) {
        Rect rect;
        GetWindowRect(window, out rect);
        return rect.Left + " " + rect.Top + " " + rect.Right + " " + rect.Bottom;
    }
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

# The next window opens where the last one was, also when that one was maximized.
[Window]::MoveWindow($app.MainWindowHandle, 40, 30, 900, 700, $true) | Out-Null
[Window]::ShowWindow($app.MainWindowHandle, 3) | Out-Null # 3: maximized
Close-Program $app
$app = Open-Program
if (-not [Window]::IsZoomed($app.MainWindowHandle)) { throw "The window is no longer maximized." }
[Window]::ShowWindow($app.MainWindowHandle, 9) | Out-Null # 9: as before
Close-Program $app
$app = Open-Program
$place = [Window]::Place($app.MainWindowHandle)
if ($place -ne "40 30 940 730") { throw "The window opened again at $place." }
Close-Program $app
Write-Host "Started and closed."
