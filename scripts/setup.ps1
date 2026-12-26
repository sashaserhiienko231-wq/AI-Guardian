# Installs the dependencies of the server and of the application.
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\project_path.ps1"

# The libraries stay in the project and do not change the Python of the computer.
Push-Location (Resolve-Path "$PSScriptRoot\..")
try {
    if (-not (Test-Path ".venv\Scripts\python.exe")) { Invoke-Checked python @("-m", "venv", ".venv") }
    Invoke-Checked (Get-ServerPython) @("-m", "pip", "install", "-r", "backend/requirements.txt")
}
finally { Pop-Location }

if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    Write-Host "The server is ready. Flutter was not found; it is needed only to build the application."
    return
}
Invoke-InProject {
    Push-Location "apps\mobile"
    try { Invoke-Checked flutter @("pub", "get") }
    finally { Pop-Location }
}
