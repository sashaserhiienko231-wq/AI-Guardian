$ErrorActionPreference = "Stop"
. "$PSScriptRoot\project_path.ps1"
Set-Location (Resolve-Path "$PSScriptRoot\..\backend")
& (Get-ServerPython) -m uvicorn app.main:app --host 127.0.0.1 --port 8000
