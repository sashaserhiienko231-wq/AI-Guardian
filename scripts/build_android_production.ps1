# Builds the Android release for publication with your own key:
# build\AI-Guardian-Android.apk and, for Google Play, build\AI-Guardian-Android.aab
# The key comes from four AI_GUARDIAN_* environment variables or from
# apps\mobile\android\key.properties; see docs\ANDROID_KEYSTORE_SETUP.md.
# Gradle stops the build when any of the values is missing.
param([switch]$SkipTests)
& "$PSScriptRoot\build_android.ps1" -Production -SkipTests:$SkipTests
