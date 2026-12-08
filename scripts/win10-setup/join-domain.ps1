<#
.SYNOPSIS
    Joins this Windows 10 machine to goadlite.local and sets static networking.
.NOTES
    Run locally on the WIN10 VM as the local Administrator, AFTER DC01 is up
    and reachable. Reboots at the end.
#>

# --- Static IP matching docs/01-architecture.md ---
$ifAlias = (Get-NetAdapter | Where-Object {$_.Status -eq "Up"} | Select-Object -First 1).Name
New-NetIPAddress -InterfaceAlias $ifAlias -IPAddress 10.10.10.20 -PrefixLength 24 -ErrorAction SilentlyContinue
Set-DnsClientServerAddress -InterfaceAlias $ifAlias -ServerAddresses 10.10.10.10

# --- Rename and join domain ---
$cred = Get-Credential -Message "Enter GOADLITE\Administrator credentials"
Rename-Computer -NewName "WIN10" -Force
Add-Computer -DomainName "goadlite.local" -Credential $cred -Restart -Force

# After reboot:
# 1. Log in as GOADLITE\jdoe (or another domain user) to confirm domain auth works.
# 2. From an elevated local session, run:
#      net localgroup administrators GOADLITE\helpdesk01 /add
#    to set up the local-admin lateral movement scenario described in
#    docs/01-architecture.md and docs/03-attack-walkthrough.md.
