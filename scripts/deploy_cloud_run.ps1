# Publishes the server on Google Cloud Run: tests, image, new version, checks. When
# a check fails, people go on using the former version. The preparation is done by
# cloud_setup.ps1, and the costs are explained in docs/CLOUD_DEPLOYMENT.md.
param([string]$Project = "ai-guardian-518913")
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\google_cloud.ps1"

Push-Location (Resolve-Path "$PSScriptRoot\..")
try {
    $url = Get-ServerUrl
    $versions = @{}
    foreach ($name in $Secrets) {
        $versions[$name] = Get-SecretVersion $name
        if (-not $versions[$name]) { throw "The secret $name is missing. Run scripts\cloud_setup.ps1 first." }
    }

    # Built apart, because it needs Flutter.
    $source = Get-Content backend\web\source.txt -ErrorAction SilentlyContinue
    if (-not $source -or $source -ne (git rev-parse HEAD:apps/mobile)) {
        throw "backend\web does not hold the browser version of this commit. Run scripts/build_web.sh in Git Bash first."
    }

    Push-Location backend
    try { Invoke-Checked (Get-ServerPython) @("-m", "pytest", "-q") }
    finally { Pop-Location }

    $version = Get-ProjectVersion
    $tag = "$version-$(git rev-parse --short HEAD)"
    # An image from files that are not committed yet must not look like the commit.
    if (git status --porcelain -- backend Dockerfile .dockerignore) { $tag += "-$(Get-Date -Format yyyyMMddHHmm)" }
    Write-Host "Building $Image`:$tag"
    Invoke-Gcloud builds submit . --config=cloudbuild.yaml "--substitutions=_IMAGE=$Image,_TAG=$tag" `
        "--service-account=projects/$Project/serviceAccounts/$BuildAccount" `
        "--gcs-source-staging-dir=$SourceBucket/source" | Out-Null

    $client = Get-Content .env -Encoding UTF8 | Where-Object { $_ -match '^\s*GOOGLE_CLIENT_ID\s*=\s*(\S+)' } |
        ForEach-Object { $Matches[1] } | Select-Object -Last 1
    if (-not $client) { throw "GOOGLE_CLIENT_ID is missing in the .env file." }
    $settings = (Get-Content cloudrun.yaml -Raw).
        Replace("CLIENT_ID.apps.googleusercontent.com", $client).
        Replace("SERVICE_URL", $url).Replace("PROJECT_ID", $Project).
        Replace("REGION-docker", "$Region-docker").Replace("server:TAG", "server:$tag")
    foreach ($name in $Secrets) {
        $settings = $settings.Replace("{name: $name, key: VERSION}", "{name: $name, key: '$($versions[$name])'}")
    }
    $server = Get-Server
    # Nobody reaches a server whose first version did not start.
    $before = if ($server) { @($server.status.traffic)[0].revisionName }
    $file = "$PWD\build\cloudrun.yaml"
    [System.IO.File]::WriteAllText($file, $settings)
    try { Invoke-Gcloud run services replace $file --region=$Region | Out-Null }
    finally { Remove-Item $file }

    try { Test-Server $url $version }
    catch {
        if ($before) {
            Write-Host "Returning to the former version $before."
            Invoke-Gcloud run services update-traffic $Service --region=$Region "--to-revisions=$before=100" | Out-Null
        }
        throw
    }
    foreach ($name in $Secrets) { Remove-OtherVersions $name $versions[$name] }
    Write-Host "AI Guardian $tag works at $url"
}
finally { Pop-Location }
