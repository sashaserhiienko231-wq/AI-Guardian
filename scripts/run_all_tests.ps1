# Runs every automatic check of the server and of the application.
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\project_path.ps1"

Invoke-InProject {
    Push-Location "backend"
    try { Invoke-Checked (Get-ServerPython) @("-m", "pytest", "-q") }
    finally { Pop-Location }

    Push-Location "apps\mobile"
    try {
        Invoke-Checked flutter @("analyze")
        Invoke-Checked flutter @("test")
    }
    finally { Pop-Location }
}
