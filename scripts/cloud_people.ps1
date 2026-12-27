# Decides who may use the server in the cloud. Every person has an own token.
#
#   scripts\cloud_people.ps1                 lists the names
#   scripts\cloud_people.ps1 -Invite olena   copies the invitation for this person
#   scripts\cloud_people.ps1 -Remove olena   shuts this person out; nobody else notices
param([string]$Invite, [string]$Remove, [string]$Project = "ai-guardian-518913")
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\google_cloud.ps1"

$url = Get-ServerUrl
$running = Test-Gcloud run services describe $Service --region=$Region
# A version that failed its checks must not be started again together with the new names.
if ($running -and "True" -ne (Invoke-Gcloud run services describe $Service --region=$Region `
            "--format=value(status.traffic[0].latestRevision)")) {
    throw "The last deployment was taken back. Repeat scripts\deploy_cloud_run.ps1 first."
}
$people = [ordered]@{}
foreach ($entry in (Get-SecretValue api-auth-token (Get-SecretVersion api-auth-token)) -split ',') {
    $name, $token = $entry -split ':'
    $people[$name] = $token
}
$changed = $false
if ($Remove) {
    if (-not $people.Contains($Remove)) { throw "There is nobody with the name $Remove." }
    if ($people.Count -eq 1) { throw "The server needs at least one person." }
    $people.Remove($Remove)
    $changed = $true
}
if ($Invite -and -not $people.Contains($Invite)) {
    if ($Invite -cnotmatch '^[a-z0-9-]{1,30}$') { throw "Use small Latin letters, digits and hyphens for the name." }
    $people[$Invite] = (New-RandomKey).TrimEnd('=')
    $changed = $true
}
if ($changed) {
    $value = ($people.GetEnumerator() | ForEach-Object { "$($_.Key):$($_.Value)" }) -join ','
    $number = Add-SecretValue api-auth-token $value
    if ($running) {
        Invoke-Gcloud run services update $Service --region=$Region "--update-secrets=API_AUTH_TOKEN=api-auth-token:$number" | Out-Null
        Test-Server $url (Get-ProjectVersion)
    }
    Remove-OtherVersions api-auth-token $number
}
if ($Invite) {
    Set-Clipboard "aiguardian://$(([uri]$url).Host)/#$($people[$Invite])"
    Write-Host "The invitation for $Invite is on the clipboard. It works like a password: send it only to this person."
}
Write-Host "People with access: $($people.Keys -join ', ')"
