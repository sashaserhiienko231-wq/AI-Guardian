# Builds the Android release for testing: build\AI-Guardian-Android.apk for phones,
# tablets and Chromebooks, and build\AI-Guardian-Android.aab, the format of Google Play.
# Both are signed with the debug certificate of this computer. Install the APK on your
# own phone, but do not publish it; see build_android_production.ps1.
# -SkipTests leaves out the tests, for example when they have just run.
param([switch]$SkipTests, [switch]$Production)
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\project_path.ps1"

$previous = $env:AI_GUARDIAN_ALLOW_DEBUG_SIGNING
$env:AI_GUARDIAN_ALLOW_DEBUG_SIGNING = if ($Production) { $null } else { "true" }
try {
    Invoke-InProject {
        Push-Location "apps\mobile"
        try {
            Initialize-Flutter -SkipTests:$SkipTests
            Invoke-Checked flutter @("build", "apk", "--release")
            Invoke-Checked flutter @("build", "appbundle", "--release")
        }
        finally { Pop-Location }

        $outputs = "apps\mobile\build\app\outputs"
        Copy-Item -Force "$outputs\flutter-apk\app-release.apk" "build\AI-Guardian-Android.apk"
        Copy-Item -Force "$outputs\bundle\release\app-release.aab" "build\AI-Guardian-Android.aab"
        Write-Fingerprint "build\AI-Guardian-Android.apk"
        Write-Fingerprint "build\AI-Guardian-Android.aab"
        if (-not $Production) { Write-Host "Signed with the debug certificate: only for testing." }
    }
}
finally { $env:AI_GUARDIAN_ALLOW_DEBUG_SIGNING = $previous }
