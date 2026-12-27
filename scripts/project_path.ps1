# Shared by the build scripts. The Android and C++ tools cannot work in a path
# with spaces or letters outside of ASCII. In that case the project folder gets
# a temporary drive letter: nothing is copied and every file stays in place.
function Invoke-InProject {
    param([Parameter(Mandatory)][scriptblock]$Action)

    $root = (Resolve-Path "$PSScriptRoot\..").Path.TrimEnd('\')
    $drive = $null
    if ($root -match '[^\x21-\x7E]') {
        $letter = [char[]]([char]'P'..[char]'Z') |
            Where-Object { -not (Test-Path "${_}:\") } |
            Select-Object -First 1
        if (-not $letter) { throw "No free drive letter between P and Z." }
        $drive = "${letter}:"
        subst $drive $root
        if ($LASTEXITCODE -ne 0) { throw "Could not assign drive $drive to the project." }
        $root = "$drive\"
    }
    Push-Location $root
    try {
        Clear-ForeignBuild (Get-Location).Path
        & $Action
    }
    finally {
        if ($drive) {
            # Dart keeps full paths here and would look for the removed drive.
            $hooks = "$root\apps\mobile\.dart_tool\hooks_runner"
            if (Test-Path $hooks) { Remove-Item -Recurse -Force $hooks }
        }
        Pop-Location
        if ($drive) { subst $drive /D }
    }
}

# Flutter records the files of a build with their full paths and deletes the ones
# it does not expect. After a change of the folder or the drive letter it would
# delete files it has just made, and CMake would refuse to continue. Such a build
# cannot be reused, so its generated files are removed.
function Clear-ForeignBuild {
    param([Parameter(Mandatory)][string]$Root)

    $records = "apps\mobile\.dart_tool\flutter_build"
    $expected = ($Root.TrimEnd('\') + "\apps\").Replace('\', '\\')
    $foreign = Get-ChildItem $records -Recurse -Filter outputs.json -ErrorAction SilentlyContinue |
        Where-Object { -not (Select-String -Path $_.FullName -SimpleMatch $expected -Quiet) }
    if ($foreign) {
        Write-Host "The last build was made under another path; building from scratch."
        foreach ($folder in @($records, "apps\mobile\build")) {
            if (Test-Path $folder) { Remove-Item -Recurse -Force $folder }
        }
    }
}

# The environment that setup.ps1 made for the server, or the common Python.
function Get-ServerPython {
    $own = "$PSScriptRoot\..\.venv\Scripts\python.exe"
    if (Test-Path $own) { (Resolve-Path $own).Path } else { "python" }
}

# Runs a program and stops the script when it fails.
function Invoke-Checked {
    param([Parameter(Mandatory)][string]$Program, [string[]]$Arguments)

    # Progress and warnings on the error stream are not failures; the exit code is.
    $ErrorActionPreference = "Continue"
    & $Program @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "'$Program $($Arguments -join ' ')' failed with exit code $LASTEXITCODE."
    }
}

# Works in the folder of the application.
function Initialize-Flutter {
    param([switch]$SkipTests)

    if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
        throw "Flutter is missing. Install Flutter 3.41.5: https://docs.flutter.dev/install"
    }
    Invoke-Checked flutter @("--version")
    Invoke-Checked flutter @("pub", "get")
    if ($SkipTests) { Write-Host "The tests are left out (-SkipTests)."; return }
    Invoke-Checked flutter @("analyze")
    Invoke-Checked flutter @("test")
}

# Prints the size and the fingerprint of a finished file and keeps the latter.
function Write-Fingerprint {
    param([Parameter(Mandatory)][string]$File)

    $hash = (Get-FileHash $File -Algorithm SHA256).Hash.ToLower()
    $name = Split-Path $File -Leaf
    [System.IO.File]::WriteAllText("$((Get-Item $File).FullName).sha256", "$hash  $name`n")
    Write-Host ("{0}  {1:N1} MB  SHA-256: {2}" -f $File, ((Get-Item $File).Length / 1MB), $hash)
}
