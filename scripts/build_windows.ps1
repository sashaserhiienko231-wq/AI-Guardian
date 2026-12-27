# Builds the Windows release and packs it: build\AI-Guardian-Windows.zip.
# Windows 11 on ARM runs the same program; Flutter cannot build an own one for it yet.
# The unpacked application stays in the folder used by Flutter:
# apps\mobile\build\windows\x64\runner\Release\ai_guardian.exe
#
# -SkipTests leaves out the tests, for example when they have just run.
# -Certificate <thumbprint> signs the program with a code signing certificate of this
# Windows user. Without one Windows SmartScreen warns before the first start.
param([switch]$SkipTests, [string]$Certificate)
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\project_path.ps1"

Invoke-InProject {
    $release = "apps\mobile\build\windows\x64\runner\Release"
    $program = "$release\ai_guardian.exe"
    Push-Location "apps\mobile"
    try {
        Initialize-Flutter -SkipTests:$SkipTests
        # Only the program of this build may be found below.
        if (Test-Path "..\..\$program") { Remove-Item "..\..\$program" }
        Invoke-Checked flutter @("build", "windows", "--release")
    }
    finally { Pop-Location }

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

    if ($Certificate) {
        $key = Get-Item "Cert:\CurrentUser\My\$Certificate"
        # Microsoft has signed its own files already.
        Get-ChildItem $release -File | Where-Object { $_.Extension -in ".exe", ".dll" } |
            Where-Object { (Get-AuthenticodeSignature $_.FullName).Status -eq "NotSigned" } |
            ForEach-Object {
                $result = Set-AuthenticodeSignature $_.FullName -Certificate $key -HashAlgorithm SHA256 `
                    -TimestampServer "http://timestamp.digicert.com"
                if ($result.Status -ne "Valid") { throw "$($_.Name) was not signed: $($result.StatusMessage)" }
            }
    }
    else { Write-Host "Not signed: Windows warns before the first start." }

    $package = "build\AI-Guardian-Windows.zip"
    New-Item -ItemType Directory -Force build | Out-Null
    Compress-Archive -Path "$release\*" -DestinationPath $package -Force
    Write-Fingerprint $package
}
