# Starts the server for this computer. One that still runs is replaced: two servers
# cannot share the port, and the old one would go on with the code of its start.
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\project_path.ps1"
$port = 8000

$listeners = Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue |
    Select-Object -ExpandProperty OwningProcess -Unique
foreach ($id in $listeners) {
    $process = Get-CimInstance Win32_Process -Filter "ProcessId = $id"
    if ($process.CommandLine -notmatch "uvicorn\s+app\.main:app") {
        throw "Port $port is used by another program: $($process.Name), process $id. Close it and try again."
    }
    Write-Host "Replacing the server that has been running since $($process.CreationDate.ToString('dd.MM.yyyy HH:mm'))."
    Stop-Process -Id $id -Force
    Wait-Process -Id $id -Timeout 10 -ErrorAction SilentlyContinue
}

# Back in the same folder after Ctrl+C, so that the same command starts it again.
Push-Location (Resolve-Path "$PSScriptRoot\..\backend")
try { & (Get-ServerPython) -m uvicorn app.main:app --host 127.0.0.1 --port $port }
finally { Pop-Location }
