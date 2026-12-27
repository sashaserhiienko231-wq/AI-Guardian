# Prepares Google Cloud for the server. What exists already stays as it is, so the
# script can be repeated. It starts nothing that costs money: docs/CLOUD_DEPLOYMENT.md
#
#   scripts\cloud_setup.ps1                              once
#   scripts\cloud_setup.ps1 -Renew google-client-secret  replaces one secret;
#                                                        the next deployment uses it
param(
    [ValidateSet("api-auth-token", "database-url", "gemini-api-key", "google-safe-browsing-api-key",
        "google-client-secret", "mail-token-key")]
    [string]$Renew,
    [string]$Project = "ai-guardian-518913"
)
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\google_cloud.ps1"
Add-Type -AssemblyName System.Windows.Forms

# Reads a value of the local settings file of the server.
function Get-LocalSetting([string]$Name) {
    $line = Get-Content "$PSScriptRoot\..\.env" -Encoding UTF8 -ErrorAction SilentlyContinue |
        Where-Object { $_ -match "^\s*$Name\s*=" } | Select-Object -Last 1
    "$line".Substring("$line".IndexOf('=') + 1).Trim().Trim('"', "'")
}

# Waits until a suitable text is copied, takes it and empties the clipboard.
function Wait-Clipboard([string]$Pattern, [string]$Request) {
    Write-Host "`n$Request" -ForegroundColor Cyan
    Write-Host "Waiting. The value is taken from the clipboard by itself and is not shown."
    $end = (Get-Date).AddMinutes(60)
    while ((Get-Date) -lt $end) {
        $text = "$(Get-Clipboard -Raw -ErrorAction SilentlyContinue)"
        if ($text -cmatch $Pattern) {
            $value = $Matches[0]
            [System.Windows.Forms.Clipboard]::Clear()
            return $value
        }
        Start-Sleep -Milliseconds 700
    }
    throw "Nothing suitable was copied within an hour."
}

function Get-NewValue([string]$Name) {
    switch ($Name) {
        # The name is for the owner of the server; people are added by cloud_people.ps1.
        "api-auth-token" { "owner:$((New-RandomKey).TrimEnd('='))" }
        "mail-token-key" { New-RandomKey }
        "gemini-api-key" { Get-LocalSetting "GEMINI_API_KEY" }
        "google-safe-browsing-api-key" { Get-LocalSetting "GOOGLE_SAFE_BROWSING_API_KEY" }
        "database-url" {
            $address = Wait-Clipboard 'postgres(ql)?://[^\s:/@''"]+:[^\s@*''"]+@[^\s/@''"]+/[^\s''"]+' `
                "Copy the connection string of the database at console.neon.tech (button Connect)."
            # The server keeps its own connections, and changes of tables need a direct one.
            $address = $address -replace '-pooler\.', '.'
            if ($address -notmatch 'sslmode=') {
                $address += $(if ($address.Contains('?')) { '&' } else { '?' }) + 'sslmode=require'
            }
            if ($address -notmatch 'sslmode=(require|verify-ca|verify-full)') { throw "The database must use SSL." }
            $address
        }
        "google-client-secret" {
            $request = "Copy a new client secret of the OAuth client at console.cloud.google.com/auth/clients."
            while (($secret = Wait-Clipboard 'GOCSPX-[A-Za-z0-9_-]{20,}' $request) -ceq
                (Get-LocalSetting "GOOGLE_CLIENT_SECRET")) {
                $request = "That was the secret of the server on this computer. Press Add secret there and copy the new one."
            }
            $secret
        }
    }
}

# A small file for a command that takes its settings only from a file.
function Use-File([string]$Content, [scriptblock]$Action) {
    $file = "$PSScriptRoot\..\build\google_cloud.json"
    New-Item -ItemType Directory -Force (Split-Path $file) | Out-Null
    [System.IO.File]::WriteAllText($file, $Content)
    try { & $Action (Resolve-Path $file).Path }
    finally { Remove-Item $file }
}

$url = Get-ServerUrl
if (-not $Renew) {
    Write-Host "Services"
    Invoke-Gcloud services enable run.googleapis.com artifactregistry.googleapis.com cloudbuild.googleapis.com `
        secretmanager.googleapis.com iam.googleapis.com cloudresourcemanager.googleapis.com `
        cloudbilling.googleapis.com billingbudgets.googleapis.com

    Write-Host "Accounts: one runs the server, one builds the image. Neither may do more than that."
    foreach ($account in $ServerAccount, $BuildAccount) {
        if (-not (Test-Gcloud iam service-accounts describe $account)) {
            Invoke-Gcloud iam service-accounts create ($account -split '@')[0]
        }
    }

    Write-Host "Storage of the images: the last two are kept"
    if (-not (Test-Gcloud artifacts repositories describe ai-guardian --location=$Region)) {
        Invoke-Gcloud artifacts repositories create ai-guardian --location=$Region `
            --repository-format=docker --disable-vulnerability-scanning
    }
    Use-File (@'
[{"name": "keep-two", "action": {"type": "Keep"}, "mostRecentVersions": {"keepCount": 2}},
 {"name": "delete-others", "action": {"type": "Delete"}, "condition": {"tagState": "any", "olderThan": "1d"}}]
'@) { param($file) Invoke-Gcloud artifacts repositories set-cleanup-policies ai-guardian --location=$Region `
            --policy=$file --no-dry-run | Out-Null }

    Write-Host "Storage of the source code: deleted after a day"
    if (-not (Test-Gcloud storage buckets describe $SourceBucket)) {
        Invoke-Gcloud storage buckets create $SourceBucket --location=$Region `
            --uniform-bucket-level-access --public-access-prevention --soft-delete-duration=0
    }
    Use-File '{"rule": [{"action": {"type": "Delete"}, "condition": {"age": 1}}]}' {
        param($file) Invoke-Gcloud storage buckets update $SourceBucket --lifecycle-file=$file | Out-Null }

    # A new account is not known everywhere at once.
    Start-Sleep -Seconds 10
    $builder = "--member=serviceAccount:$BuildAccount"
    Invoke-Gcloud projects add-iam-policy-binding $Project $builder --role=roles/logging.logWriter --condition=None | Out-Null
    Invoke-Gcloud artifacts repositories add-iam-policy-binding ai-guardian --location=$Region $builder `
        --role=roles/artifactregistry.writer | Out-Null
    Invoke-Gcloud storage buckets add-iam-policy-binding $SourceBucket $builder --role=roles/storage.objectViewer | Out-Null

    Write-Host "Costs: Google pauses the server at 5 USD a month and writes to you before that"
    $billing = Invoke-Gcloud billing projects describe $Project "--format=value(billingAccountName)"
    $budgets = "https://billingbudgets.googleapis.com/v1/$billing/budgets"
    $headers = @{ Authorization = "Bearer $(Invoke-Gcloud auth print-access-token)"; "x-goog-user-project" = $Project }
    if ((Invoke-RestMethod $budgets -Headers $headers).budgets.displayName -notcontains "ai-guardian") {
        # This is about what the free amount of Cloud Run would cost. The type "spend cap" accepts only these settings.
        Invoke-RestMethod $budgets -Method Post -Headers $headers -ContentType application/json -Body (@{
                displayName = "ai-guardian"
                budgetFilter = @{ projects = @("projects/$Project"); services = @("services/152E-C115-5142")
                    creditTypesTreatment = "EXCLUDE_ALL_CREDITS"; calendarPeriod = "MONTH" }
                amount = @{ specifiedAmount = @{ units = "5" } }
                thresholdRules = @(0.5, 0.8, 1.0 | ForEach-Object { @{ thresholdPercent = $_ } })
                notificationsRule = @{ enableProjectLevelRecipients = $true }
                spendCap = @{ inputState = "CONFIGURED" }
            } | ConvertTo-Json -Depth 5) | Out-Null
    }

    Write-Host "Log: addresses with a search text or a sign-in code are not kept"
    $sink = Invoke-Gcloud logging sinks describe _Default "--format=value(exclusions.name)"
    if ("$sink" -notmatch "requests-with-query") {
        Use-File (@'
{"--add-exclusion": {"name": "requests-with-query",
  "filter": "resource.type=\"cloud_run_revision\" AND httpRequest.requestUrl:\"?\""}}
'@) { param($file) Invoke-Gcloud logging sinks update _Default --flags-file=$file | Out-Null }
    }
}

foreach ($name in $(if ($Renew) { $Renew } else { $Secrets })) {
    if (-not (Test-Gcloud secrets describe $name)) {
        Invoke-Gcloud secrets create $name --replication-policy=automatic
    }
    Invoke-Gcloud secrets add-iam-policy-binding $name "--member=serviceAccount:$ServerAccount" `
        --role=roles/secretmanager.secretAccessor | Out-Null
    if ($Renew -or -not (Get-SecretVersion $name)) {
        $number = Add-SecretValue $name (Get-NewValue $name)
        Write-Host "Secret $name`: version $number is stored."
    }
    else { Write-Host "Secret $name is there." }
}
Write-Host "`nReady. The next step is scripts\deploy_cloud_run.ps1"
Write-Host "Redirect address for the OAuth client: $url/api/v1/mail/callback"
