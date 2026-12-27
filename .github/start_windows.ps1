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

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$screen = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
$image = New-Object System.Drawing.Bitmap $screen.Width, $screen.Height
[System.Drawing.Graphics]::FromImage($image).CopyFromScreen(0, 0, 0, 0, $image.Size)
New-Item -ItemType Directory -Force (Split-Path $Picture) | Out-Null
$image.Save("$PWD\$Picture")
$app.Refresh()
Write-Host "Memory: $([math]::Round($app.WorkingSet64 / 1MB)) MB"

$app.CloseMainWindow() | Out-Null
if (-not $app.WaitForExit(10000)) { throw "The program did not close." }
if ($app.ExitCode -ne 0) { throw "The program ended with code $($app.ExitCode)." }
Write-Host "Started and closed."
