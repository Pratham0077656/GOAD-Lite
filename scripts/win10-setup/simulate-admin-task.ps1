<#
.SYNOPSIS
    Creates a scheduled task on WIN10 that runs as svc_backup, simulating
    the common real-world pattern of a privileged account used for routine
    maintenance on a lower-tier workstation. This is what gives lateral
    movement (helpdesk01's local admin rights) an actual payoff: once an
    attacker is local admin on this box, dumping LSASS recovers svc_backup's
    credentials directly.
.NOTES
    Run ON WIN10, after it is domain-joined, authenticated as a domain admin
    (e.g. svc_backup itself, or GOADLITE\Administrator entering svc_backup's
    credential when prompted).
#>

$cred = Get-Credential -UserName "GOADLITE\svc_backup" -Message "Enter svc_backup's password (the account this task will run as)"

$action  = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -WindowStyle Hidden -Command `"Get-Service | Out-Null`""
$trigger = New-ScheduledTaskTrigger -Daily -At "3:00AM"
$principal = New-ScheduledTaskPrincipal -UserId "GOADLITE\svc_backup" -LogonType Password -RunLevel Highest

Register-ScheduledTask -TaskName "Nightly Backup Status Check" `
    -Action $action -Trigger $trigger -Principal $principal `
    -Description "Checks backup job status - runs as the backup service account" `
    -User "GOADLITE\svc_backup" -Password $cred.GetNetworkCredential().Password

Write-Host "[+] Scheduled task created. It will log svc_backup on (and cache its token/credential" -ForegroundColor Green
Write-Host "    material in LSASS) each time it runs. To trigger it immediately for lab purposes:" -ForegroundColor Green
Write-Host '    Start-ScheduledTask -TaskName "Nightly Backup Status Check"' -ForegroundColor Green
Write-Host ""
Write-Host "[*] Verify svc_backup's token is present after running it:" -ForegroundColor Cyan
Write-Host '    query user   # look for svc_backup in the session list, or check via Mimikatz sekurlsa::logonpasswords' -ForegroundColor Cyan
