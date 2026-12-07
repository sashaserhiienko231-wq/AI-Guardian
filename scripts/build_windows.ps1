$ErrorActionPreference = "Stop"

$root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$backend = Join-Path $root "backend"
$mobile = Join-Path $root "apps\mobile"
$packageRoot = Join-Path $root "artifacts\windows"
$buildId = [Guid]::NewGuid().ToString("N")
$tempRoot = Join-Path (Join-Path $env:LOCALAPPDATA "AGB") $buildId
$mobileStage = Join-Path $tempRoot "mobile"
$backendDist = Join-Path $tempRoot "backend-dist"
$backendWork = Join-Path $tempRoot "backend-work"
$package = Join-Path $packageRoot (
    "AG_" + (Get-Date -Format "yyyyMMdd") + "_" + $buildId.Substring(0, 8)
)

$pythonCommand = Get-Command python -ErrorAction SilentlyContinue
if ($null -eq $pythonCommand) {
    throw "Python is required to build the Backend. Install Python 3.11 or newer and retry."
}
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    throw "Flutter is required to build the Windows application."
}

& python -m PyInstaller --version | Out-Null
if ($LASTEXITCODE -ne 0) {
    throw "PyInstaller is missing. Install the build requirements from backend\requirements-build.txt."
}

New-Item -ItemType Directory -Path $packageRoot -Force | Out-Null
New-Item -ItemType Directory -Path $tempRoot -Force | Out-Null
New-Item -ItemType Directory -Path $mobileStage | Out-Null
New-Item -ItemType Directory -Path $backendDist | Out-Null
New-Item -ItemType Directory -Path $backendWork | Out-Null

$buildSucceeded = $false
try {
    & robocopy $mobile $mobileStage /E `
        /NFL /NDL /NJH /NJS /NC /NS /NP `
        /XD build .dart_tool .idea .gradle ephemeral ephemeral.stale
    if ($LASTEXITCODE -gt 7) {
        throw "Failed to stage the Flutter Windows project."
    }

    Push-Location $backend
    try {
        $previousErrorActionPreference = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        & python -m PyInstaller --noconfirm --clean --log-level WARN `
            --distpath $backendDist `
            --workpath $backendWork `
            (Join-Path $backend "ai_guardian_backend.spec")
        $pyinstallerExitCode = $LASTEXITCODE
        $ErrorActionPreference = $previousErrorActionPreference
        if ($pyinstallerExitCode -ne 0) {
            throw "PyInstaller failed to package the Backend."
        }
    }
    finally {
        Pop-Location
    }

    Push-Location $mobileStage
    try {
        if (-not (Test-Path -LiteralPath (Join-Path $mobileStage ".dart_tool\package_config.json"))) {
            & flutter pub get
            if ($LASTEXITCODE -ne 0) {
                throw "Flutter dependency resolution failed."
            }
        }
        & flutter build windows --release --no-tree-shake-icons
        if ($LASTEXITCODE -ne 0) {
            throw "Flutter Windows Release build failed."
        }
    }
    finally {
        Pop-Location
    }

    $flutterOutput = Join-Path $mobileStage "build\windows\x64\runner\Release"
    $requiredFiles = @(
        (Join-Path $flutterOutput "ai_guardian.exe"),
        (Join-Path $flutterOutput "flutter_windows.dll"),
        (Join-Path $flutterOutput "data\app.so"),
        (Join-Path $flutterOutput "data\icudtl.dat"),
        (Join-Path $flutterOutput "data\flutter_assets\FontManifest.json"),
        (Join-Path $flutterOutput "data\flutter_assets\fonts\MaterialIcons-Regular.otf"),
        (Join-Path $backendDist "ai_guardian_backend\ai_guardian_backend.exe")
    )
    foreach ($file in $requiredFiles) {
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
            throw "Required Release file is missing: $file"
        }
    }

    New-Item -ItemType Directory -Path $package | Out-Null
    Copy-Item -Path (Join-Path $flutterOutput "*") -Destination $package -Recurse
    New-Item -ItemType Directory -Path (Join-Path $package "backend") | Out-Null
    Copy-Item -Path (Join-Path $backendDist "ai_guardian_backend\*") `
        -Destination (Join-Path $package "backend") -Recurse
    Rename-Item -LiteralPath (Join-Path $package "ai_guardian.exe") `
        -NewName "AI Guardian.exe"

    $vswhere = Join-Path ${env:ProgramFiles(x86)} `
        "Microsoft Visual Studio\Installer\vswhere.exe"
    if (-not (Test-Path -LiteralPath $vswhere -PathType Leaf)) {
        throw "Visual Studio Installer's vswhere.exe is required to package the C++ runtime."
    }
    $visualStudio = & $vswhere -latest -prerelease -products "*" `
        -property installationPath
    if ($LASTEXITCODE -ne 0 -or -not $visualStudio) {
        throw "Could not locate Visual Studio to package the C++ runtime."
    }
    $redistRoot = Join-Path $visualStudio "VC\Redist\MSVC"
    $latestRedist = Get-ChildItem -LiteralPath $redistRoot -Directory |
        Where-Object { $_.Name -match '^\d+(\.\d+){1,3}$' } |
        Sort-Object { [version]$_.Name } -Descending |
        Select-Object -First 1
    $runtimeDirectory = Get-ChildItem `
        -LiteralPath (Join-Path $latestRedist.FullName "x64") `
        -Directory -Filter "Microsoft.VC*.CRT" |
        Select-Object -First 1
    if (-not $runtimeDirectory) {
        throw "The x64 Visual C++ redistributable files were not found."
    }
    foreach ($runtimeDll in @("MSVCP140.dll", "VCRUNTIME140.dll", "VCRUNTIME140_1.dll")) {
        if (-not (Test-Path -LiteralPath (Join-Path $runtimeDirectory.FullName $runtimeDll) -PathType Leaf)) {
            throw "Required x64 runtime DLL is missing: $runtimeDll"
        }
    }
    Copy-Item -Path (Join-Path $runtimeDirectory.FullName "*.dll") `
        -Destination $package -Force

    & python (Join-Path $PSScriptRoot "smoke_packaged_backend.py") `
        (Join-Path $package "backend\ai_guardian_backend.exe")
    if ($LASTEXITCODE -ne 0) {
        throw "The packaged Backend migration smoke test failed."
    }

    @'
AI Guardian for Windows

Start the application by double-clicking "AI Guardian.exe".
The launcher starts the bundled local Backend and opens the Flutter interface
after the health and database readiness checks pass. Keep the complete folder
together; the "backend" directory is required.

User data is stored separately in:
%LOCALAPPDATA%\AI Guardian
This folder contains the SQLite database, DPAPI-protected authentication key,
optional config.env, and rotating logs. Do not delete it to update the app.

Optional AI/provider settings can be added to:
%LOCALAPPDATA%\AI Guardian\config.env
See config.env.example in this folder. Never put signing keys in this file.

On first launch the app creates a desktop shortcut. Copy the complete Release
folder to a writable location on a compatible Windows 10/11 computer.
The app does not require Python or a separately installed Visual C++
Redistributable on the target computer; the x64 runtime files are bundled.
When first launched from a project Release folder, an existing project-root
.env can supply Gemini settings and is left unchanged. Gemini credentials are
stored in the current user's DPAPI-protected provider-credentials.dpapi file.
'@ | Set-Content -LiteralPath (Join-Path $package "README.txt") -Encoding UTF8

    @'
# Optional AI/provider settings for %LOCALAPPDATA%\AI Guardian\config.env
AI_PROVIDER=gemini
# Gemini keys are migrated from an existing project .env and protected with DPAPI.
# Do not put an API key in this file.
# OPENAI_API_KEY=
# OLLAMA_BASE_URL=http://127.0.0.1:11434
# OLLAMA_MODEL=llama3.2
# SAFE_BROWSING_API_KEY=
'@ | Set-Content -LiteralPath (Join-Path $package "config.env.example") -Encoding UTF8

    $launcher = Join-Path $package "AI Guardian.exe"
    $smokeProcess = Start-Process -FilePath $launcher `
        -ArgumentList "--launcher-smoke-test" -PassThru
    if (-not $smokeProcess.WaitForExit(180000)) {
        Stop-Process -Id $smokeProcess.Id -Force
        throw "The packaged launcher smoke test timed out."
    }
    if ($smokeProcess.ExitCode -ne 0) {
        throw "The packaged launcher smoke test failed."
    }

    $hash = (Get-FileHash -LiteralPath $launcher -Algorithm SHA256).Hash
    Write-Host "Windows package: $package"
    Write-Host "Windows EXE SHA-256: $hash"
    $buildSucceeded = $true
}
finally {
    if ($buildSucceeded -and (Test-Path -LiteralPath $tempRoot -PathType Container)) {
        & python -c "import shutil, sys; shutil.rmtree(sys.argv[1])" $tempRoot
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "Could not remove the temporary build staging folder: $tempRoot"
        }
    }
    elseif (Test-Path -LiteralPath $tempRoot -PathType Container) {
        Write-Warning "Build staging was preserved for diagnosis: $tempRoot"
    }
}
