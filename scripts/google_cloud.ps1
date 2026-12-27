# Shared by the scripts for Google Cloud. Every command names the project itself, so
# the gcloud settings of this computer stay as they are.
. "$PSScriptRoot\project_path.ps1"

$Region = "us-central1"
$Service = "ai-guardian"
$Image = "$Region-docker.pkg.dev/$Project/ai-guardian/server"
$ServerAccount = "ai-guardian-server@$Project.iam.gserviceaccount.com"
$BuildAccount = "ai-guardian-build@$Project.iam.gserviceaccount.com"
$SourceBucket = "gs://$Project-ai-guardian-source"
# Six versions are free, so each secret keeps only the one in use.
$Secrets = @("api-auth-token", "database-url", "gemini-api-key",
    "google-safe-browsing-api-key", "google-client-secret", "mail-token-key")

$Gcloud = @(
    (Get-Command gcloud.cmd -ErrorAction SilentlyContinue).Source
    foreach ($folder in ${env:ProgramFiles(x86)}, $env:ProgramFiles, $env:LOCALAPPDATA) {
        "$folder\Google\Cloud SDK\google-cloud-sdk\bin\gcloud.cmd"
    }
) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1

# Runs a command and returns its answer; the script stops when it fails.
function Invoke-Gcloud {
    # Progress on the error stream is not a failure; the exit code is.
    $ErrorActionPreference = "Continue"
    & $Gcloud @args --project=$Project --quiet
    if ($LASTEXITCODE -ne 0) { throw "'gcloud $($args -join ' ')' failed with exit code $LASTEXITCODE." }
}

# Whether a describing command finds something.
function Test-Gcloud {
    $ErrorActionPreference = "SilentlyContinue"
    & $Gcloud @args --project=$Project --quiet 2>$null | Out-Null
    $LASTEXITCODE -eq 0
}

# Checks the program, the sign-in and the project. Returns the address of the server.
function Get-ServerUrl {
    if (-not $Gcloud) {
        throw "The Google Cloud CLI is missing. Install it once: winget install --id Google.CloudSDK --exact"
    }
    if (-not (& $Gcloud auth list --filter=status:ACTIVE "--format=value(account)")) {
        throw "Nobody is signed in. Run once: & '$Gcloud' auth login"
    }
    $number = Invoke-Gcloud projects describe $Project "--format=value(projectNumber)"
    "https://$Service-$number.$Region.run.app"
}

# --- Secrets: never in a command line, in a file or on the screen ----------------

function New-RandomKey {
    $bytes = New-Object byte[] 32
    [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    [Convert]::ToBase64String($bytes).Replace('+', '-').Replace('/', '_')
}

# All versions that are not destroyed, the newest first.
function Get-SecretVersions([string]$Name) {
    foreach ($line in Invoke-Gcloud secrets versions list $Name "--format=value(name,state)") {
        $path, $state = $line -split '\s+'
        if ($state -ne "DESTROYED") { [pscustomobject]@{ Number = ($path -split '/')[-1]; State = $state } }
    }
}

function Get-SecretVersion([string]$Name) {
    Get-SecretVersions $Name | Where-Object State -eq "ENABLED" | Select-Object -First 1 -ExpandProperty Number
}

# Asked for as Base64, because PowerShell would hide a mark of the encoding at the start.
function Get-SecretValue([string]$Name, [string]$Number) {
    $data = Invoke-Gcloud secrets versions access $Number "--secret=$Name" "--format=get(payload.data)"
    [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($data.Replace('-', '+').Replace('_', '/')))
}

# Stores a new version and returns its number.
function Add-SecretValue([string]$Name, [string]$Value) {
    if ($Value -cnotmatch '^[\x21-\x7E]+$') { throw "The value for $Name is empty or contains unusual characters." }
    $start = New-Object System.Diagnostics.ProcessStartInfo $Gcloud,
        "secrets versions add $Name --data-file=- --project=$Project --quiet"
    $start.UseShellExecute = $false
    $start.RedirectStandardInput = $true
    $encoding = [Console]::InputEncoding
    try {
        # In a console with UTF-8, .NET would write the mark of the encoding first.
        [Console]::InputEncoding = [System.Text.Encoding]::ASCII
        $process = [System.Diagnostics.Process]::Start($start)
    } finally { [Console]::InputEncoding = $encoding }
    $bytes = [System.Text.Encoding]::ASCII.GetBytes($Value)
    $process.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
    $process.StandardInput.Close()
    $process.WaitForExit()
    if ($process.ExitCode -ne 0) { throw "The secret $Name was not stored." }
    $number = Get-SecretVersion $Name
    # A line break or a mark of the encoding at an edge would be hard to find later.
    if ((Get-SecretValue $Name $number) -cne $Value) {
        Invoke-Gcloud secrets versions destroy $number "--secret=$Name" | Out-Null
        throw "The stored value of $Name differs from the given one, so it was removed again."
    }
    $number
}

# Also a disabled version counts as one of the six free ones, therefore it is destroyed.
function Remove-OtherVersions([string]$Name, [string]$InUse) {
    foreach ($version in Get-SecretVersions $Name) {
        if ($version.Number -ne $InUse) {
            Invoke-Gcloud secrets versions destroy $version.Number "--secret=$Name" | Out-Null
        }
    }
}

# --- The running server ---------------------------------------------------------

# The server as Google describes it, and nothing before the first deployment.
function Get-Server {
    # A question about this one service would fail in the same way without the service and without a connection.
    $services = Invoke-Gcloud run services list --region=$Region --format=json | Out-String | ConvertFrom-Json
    $services | Where-Object { $_.metadata.name -eq $Service }
}

# Throws unless the server works and refuses strangers.
function Test-Server([string]$Url, [string]$Version) {
    $health = Invoke-RestMethod "$Url/health" -TimeoutSec 120
    if ($health.status -ne "ok" -or $health.version -ne $Version) {
        throw "$Url/health does not answer with version $Version."
    }
    $ready = Invoke-RestMethod "$Url/ready" -TimeoutSec 60
    if ($ready.components.database -ne "ready") { throw "$Url/ready reports a problem with the database." }
    $page = Invoke-RestMethod "$Url/version.json" -TimeoutSec 60
    if ($page.version -ne $Version) { throw "$Url does not hand out the browser version $Version." }
    $code = 200
    try { Invoke-RestMethod "$Url/api/v1/session" -TimeoutSec 60 | Out-Null }
    catch { $code = [int]$_.Exception.Response.StatusCode }
    if ($code -ne 401) { throw "Without a token the server must answer 401, but it answered $code." }
}

function Get-ProjectVersion {
    $settings = Get-Content "$PSScriptRoot\..\backend\app\core\config.py" -Raw
    [regex]::Match($settings, '(?m)^VERSION = "([\d.]+)"').Groups[1].Value
}
