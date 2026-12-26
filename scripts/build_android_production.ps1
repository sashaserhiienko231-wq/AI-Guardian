# Builds the Android release for publication with your own key:
# build\AI-Guardian-Android.apk
# The key comes from four AI_GUARDIAN_* environment variables or from
# apps\mobile\android\key.properties; see docs\ANDROID_KEYSTORE_SETUP.md.
# Gradle stops the build when any of the values is missing.
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\project_path.ps1"

$previous = $env:AI_GUARDIAN_ALLOW_DEBUG_SIGNING
$env:AI_GUARDIAN_ALLOW_DEBUG_SIGNING = $null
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
        Write-Host "build\AI-Guardian-Android.apk (production key) SHA-256: $hash"
    }
}
finally { $env:AI_GUARDIAN_ALLOW_DEBUG_SIGNING = $previous }
