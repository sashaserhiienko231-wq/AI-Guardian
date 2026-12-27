# Decides who may use the server in the cloud. Every person has an own token.
#
#   scripts\cloud_people.ps1                 lists the names
#   scripts\cloud_people.ps1 -Invite olena   copies the invitation for this person
#   scripts\cloud_people.ps1 -Remove olena   shuts this person out; nobody else notices
param([string]$Invite, [string]$Remove, [string]$Project = "ai-guardian-518913")
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\google_cloud.ps1"

$url = Get-ServerUrl
$server = Get-Server
# A version that did not start or failed its checks must not be started again together with the new names.
if ($server -and -not (@($server.status.traffic)[0].latestRevision -and
        $server.status.latestCreatedRevisionName -eq $server.status.latestReadyRevisionName)) {
    throw "The last version of the server did not start yet or was taken back. Wait a minute and repeat this; " +
        "if it stays so, repeat scripts\deploy_cloud_run.ps1 first."
}
$number = Get-SecretVersion api-auth-token
# After an interrupted change the new list is stored, but the server still uses the former one.
$pending = $server -and $number -ne ($server.spec.template.spec.containers[0].env |
    Where-Object name -eq API_AUTH_TOKEN).valueFrom.secretKeyRef.key
$people = [ordered]@{}
foreach ($entry in (Get-SecretValue api-auth-token $number) -split ',') {
    $name, $token = $entry -split ':'
    $people[$name] = $token
}
$changed = $false
if ($Remove) {
    if ($people.Contains($Remove)) {
        if ($people.Count -eq 1) { throw "The server needs at least one person." }
        $people.Remove($Remove)
        $changed = $true
    }
    elseif (-not $pending) { throw "There is nobody with the name $Remove." }
}
if ($Invite -and -not $people.Contains($Invite)) {
    if ($Invite -cnotmatch '^[a-z0-9-]{1,30}$') { throw "Use small Latin letters, digits and hyphens for the name." }
    $people[$Invite] = (New-RandomKey).TrimEnd('=')
    $changed = $true
}
if ($changed) {
    $value = ($people.GetEnumerator() | ForEach-Object { "$($_.Key):$($_.Value)" }) -join ','
    $number = Add-SecretValue api-auth-token $value
}
if ($changed -or $pending) {
    if ($server) {
        Invoke-Gcloud run services update $Service --region=$Region "--update-secrets=API_AUTH_TOKEN=api-auth-token:$number" | Out-Null
        Test-Server $url (Get-ProjectVersion)
    }
    Remove-OtherVersions api-auth-token $number
}
if ($Remove) {
    # It belongs to the personal key of this person, and the server does not know the name to a key.
    Write-Host "The data of $Remove stays on the server, see docs\CLOUD_DEPLOYMENT.md."
}
if ($Invite) {
    Set-Clipboard "aiguardian://$(([uri]$url).Host)/#$($people[$Invite])"
    Write-Host "The invitation for $Invite is on the clipboard. It works like a password: send it only to this person."
}
Write-Host "People with access: $($people.Keys -join ', ')"
