# Builds the Windows release and packs it: build\AI-Guardian-Windows.zip
# The unpacked application stays in the folder used by Flutter:
# apps\mobile\build\windows\x64\runner\Release\ai_guardian.exe
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\project_path.ps1"

Invoke-InProject {
    Push-Location "apps\mobile"
    try {
        Invoke-Checked flutter @("build", "windows", "--release")
    }
    finally { Pop-Location }

    $release = "apps\mobile\build\windows\x64\runner\Release"
    foreach ($file in @(
        "ai_guardian.exe",
        "flutter_windows.dll",
        "msvcp140.dll",
        "vcruntime140.dll",
        "vcruntime140_1.dll",
        "README.txt",
        "data\app.so",
        "data\icudtl.dat",
        "data\flutter_assets\assets\data\security_rules.json"
    )) {
        if (-not (Test-Path "$release\$file" -PathType Leaf)) {
            throw "Required Windows release file is missing: $file"
        }
    }

    $package = "build\AI-Guardian-Windows.zip"
    Compress-Archive -Path "$release\*" -DestinationPath $package -Force
    $hash = (Get-FileHash $package -Algorithm SHA256).Hash
    Write-Host "$package SHA-256: $hash"
}
