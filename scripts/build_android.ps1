# Builds the Android release for testing: build\AI-Guardian-Android.apk
# Without a configured production key it is signed with the debug certificate of
# this computer. Install it on your own phone, but do not publish it; see
# build_android_production.ps1.
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\project_path.ps1"

$previous = $env:AI_GUARDIAN_ALLOW_DEBUG_SIGNING
$env:AI_GUARDIAN_ALLOW_DEBUG_SIGNING = "true"
try {
    Invoke-InProject {
        Push-Location "apps\mobile"
        try {
            Invoke-Checked flutter @("build", "apk", "--release")
        }
        finally { Pop-Location }
        Copy-Item -Force "apps\mobile\build\app\outputs\flutter-apk\app-release.apk" `
            "build\AI-Guardian-Android.apk"
        $hash = (Get-FileHash "build\AI-Guardian-Android.apk" -Algorithm SHA256).Hash
        Write-Host "build\AI-Guardian-Android.apk SHA-256: $hash"
    }
}
finally { $env:AI_GUARDIAN_ALLOW_DEBUG_SIGNING = $previous }
