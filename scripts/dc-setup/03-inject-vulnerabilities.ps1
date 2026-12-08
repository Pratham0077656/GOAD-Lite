<#
.SYNOPSIS
    Introduces the intentional misconfigurations that make goadlite.local exploitable.
    Each block is commented with WHAT it does and WHY it's exploitable, so you can
    explain it in an interview, not just run it.
.NOTES
    Run on DC01 AFTER 02-create-users-ous.ps1.
    Run as GOADLITE\Administrator.
#>

Import-Module ActiveDirectory
$DomainDN = (Get-ADDomain).DistinguishedName

# =====================================================================
# 1. KERBEROASTING
#    Setting an SPN on a USER account (not a computer/gMSA) means any
#    authenticated domain user can request a Kerberos service ticket
#    for it and crack the ticket's encrypted portion offline, since
#    it's encrypted with a key derived from the account's password.
#    A weak password = crackable in minutes with a wordlist/rules.
# =====================================================================
Write-Host "[*] Setting SPN on svc_sql (Kerberoasting target)..." -ForegroundColor Cyan
setspn -A "MSSQLSvc/dc01.goadlite.local:1433" svc_sql

Write-Host "[*] Setting a WEAK, crackable password on svc_sql..." -ForegroundColor Cyan
$WeakPwd = Read-Host "Enter a disposable weak lab password for svc_sql" -AsSecureString
Set-ADAccountPassword -Identity "svc_sql" -NewPassword $WeakPwd -Reset

# =====================================================================
# 2. AS-REP ROASTING
#    Disabling Kerberos pre-authentication means an attacker can
#    request an AS-REP for this account WITHOUT knowing its password
#    first. Part of that reply is encrypted with the account's password
#    hash, so it can be cracked offline the same way as a Kerberoast
#    ticket — no interaction with the account or MFA ever happens.
# =====================================================================
Write-Host "[*] Disabling Kerberos pre-auth on svc_web (AS-REP Roasting target)..." -ForegroundColor Cyan
Set-ADAccountControl -Identity "svc_web" -DoesNotRequirePreAuth $true

# =====================================================================
# 3. ACL ABUSE CHAIN
#    Two INDEPENDENT findings are created here. They do not chain into
#    each other - document them as separate findings, not one path:
#
#    (a) asmith -> GenericAll -> jdoe
#        A direct object-takeover finding (reset jdoe's password, read
#        everything). Dead-ends at jdoe, a standard user - useful to
#        show in BloodHound as "ACL sprawl exists even where it doesn't
#        reach Tier 0," which is a legitimate, separately-reportable risk.
#
#    (b) HelpDesk group -> GenericWrite + ForceChangePassword -> svc_backup
#        The actual Tier-0 path. helpdesk01 is a member of HelpDesk.
#
#    IMPORTANT CORRECTION: plain GenericWrite is NOT sufficient by itself
#    to reset a password over LDAP (unicodePwd write and a direct reset
#    both require the "User-Force-Change-Password" CONTROL ACCESS RIGHT,
#    a distinct extended right, not a property-write permission). GenericWrite
#    alone *is* sufficient for the Shadow Credentials technique (it only
#    needs WriteProperty on msDS-KeyCredentialLink, which GenericWrite covers).
#    To make BOTH exploitation methods in 05-acl-abuse.sh actually work as
#    written, we grant GenericWrite AND the ForceChangePassword extended
#    right explicitly below, rather than assuming one implies the other.
# =====================================================================
Write-Host "[*] Granting asmith GenericAll over jdoe (standalone finding, does not chain further)..." -ForegroundColor Cyan
$jdoe    = Get-ADUser -Identity "jdoe"
$asmith  = Get-ADUser -Identity "asmith"
$acl     = Get-Acl "AD:\$($jdoe.DistinguishedName)"
$sid     = New-Object System.Security.Principal.SecurityIdentifier ($asmith.SID)
$identity = [System.Security.Principal.IdentityReference] $sid
$adRight  = [System.DirectoryServices.ActiveDirectoryRights] "GenericAll"
$type     = [System.Security.AccessControl.AccessControlType] "Allow"
$inheritanceType = [System.DirectoryServices.ActiveDirectorySecurityInheritance] "All"
$ace = New-Object System.DirectoryServices.ActiveDirectoryAccessRule($identity,$adRight,$type,$inheritanceType)
$acl.AddAccessRule($ace)
Set-Acl -Path "AD:\$($jdoe.DistinguishedName)" -AclObject $acl

Write-Host "[*] Granting HelpDesk group GenericWrite over svc_backup..." -ForegroundColor Cyan
$svcBackup = Get-ADUser -Identity "svc_backup"
$helpdeskGroup = Get-ADGroup -Identity "HelpDesk"
$acl2 = Get-Acl "AD:\$($svcBackup.DistinguishedName)"
$sid2 = New-Object System.Security.Principal.SecurityIdentifier ($helpdeskGroup.SID)
$identity2 = [System.Security.Principal.IdentityReference] $sid2
$adRight2  = [System.DirectoryServices.ActiveDirectoryRights] "GenericWrite"
$ace2 = New-Object System.DirectoryServices.ActiveDirectoryAccessRule($identity2,$adRight2,$type,$inheritanceType)
$acl2.AddAccessRule($ace2)
Set-Acl -Path "AD:\$($svcBackup.DistinguishedName)" -AclObject $acl2

Write-Host "[*] Also granting HelpDesk group the explicit ForceChangePassword extended right over svc_backup..." -ForegroundColor Cyan
# GUID below is the well-known "User-Force-Change-Password" control access right.
$forceChangePwdGuid = New-Object Guid "00299570-246d-11d0-a768-00aa006e0529"
$acl3 = Get-Acl "AD:\$($svcBackup.DistinguishedName)"
$extendedRight = [System.DirectoryServices.ActiveDirectoryRights] "ExtendedRight"
$ace3 = New-Object System.DirectoryServices.ActiveDirectoryAccessRule(
    $identity2, $extendedRight, $type, $forceChangePwdGuid, $inheritanceType)
$acl3.AddAccessRule($ace3)
Set-Acl -Path "AD:\$($svcBackup.DistinguishedName)" -AclObject $acl3

# Verify the ACEs landed as expected before moving on:
#   dsacls "CN=svc_backup,OU=Admins,DC=goadlite,DC=local" | findstr /I "helpdesk"
# You should see both a WRITE PROPERTY (generic write) line and a
# CONTROL ACCESS RIGHT (force change password) line for GOADLITE\HelpDesk.
#
# Result: helpdesk01 (member of HelpDesk) can use EITHER
#   - Shadow Credentials (via the GenericWrite->msDS-KeyCredentialLink edge), or
#   - A direct password reset (via the explicit ForceChangePassword right)
# against svc_backup. asmith's GenericAll on jdoe remains a separate,
# non-chaining finding - report it independently.

# =====================================================================
# 4. DCSYNC RIGHTS - VALIDATE, DON'T ASSUME
#    Domain Controllers, Domain Admins, Enterprise Admins, and
#    Administrators are granted "Replicating Directory Changes" and
#    "Replicating Directory Changes All" on the domain head object by
#    DEFAULT in a fresh forest (inherited via the domain root ACL, not
#    something this script adds). Since svc_backup was added to Domain
#    Admins in 02-create-users-ous.ps1, it inherits DCSync rights - but
#    confirm this explicitly rather than taking it on faith, since a
#    hardened or previously-modified environment may have these rights
#    stripped from Domain Admins and delegated elsewhere instead.
#
#    Run this check now and keep the output for your report:
# =====================================================================
Write-Host "[*] Validating DCSync-capable principals on the domain NC..." -ForegroundColor Cyan
dsacls "$DomainDN" | Select-String "Replicating Directory Changes"
Write-Host "[*] Confirm 'GOADLITE\Domain Admins' (and therefore svc_backup) appears above" -ForegroundColor Yellow
Write-Host "    with BOTH 'Replicating Directory Changes' and '...Changes All'." -ForegroundColor Yellow

# Optional - for a more realistic "non-DA account with standalone DCSync
# rights" finding (a common real-world over-delegation mistake), uncomment
# to grant replication rights directly to helpdesk01 WITHOUT making it a DA:
<#
Write-Host "[*] (Optional) Granting helpdesk01 DCSync rights directly..." -ForegroundColor Cyan
dsacls "$DomainDN" /G "GOADLITE\helpdesk01:CA;Replicating Directory Changes"
dsacls "$DomainDN" /G "GOADLITE\helpdesk01:CA;Replicating Directory Changes All"
# Then validate the same way as above:
#   dsacls "$DomainDN" | Select-String "helpdesk01"
#>

# =====================================================================
# 5. LATERAL MOVEMENT - WITH A REAL PAYOFF, NOT A DEAD END
#    helpdesk01 is local admin on WIN10 (run the net localgroup command
#    below on WIN10 itself). On its own this reaches nothing new. To give
#    lateral movement an actual purpose, WIN10 is also configured with a
#    scheduled task that runs as svc_backup (simulating a recurring
#    "domain admin checks backup job status" maintenance task) - a very
#    common real-world pattern that leaves Tier-0 credentials sitting in
#    LSASS memory on a Tier-2 workstation. Compromising WIN10 via
#    helpdesk01's local admin rights and dumping LSASS therefore yields
#    svc_backup's credentials directly - a SECOND, INDEPENDENT path to
#    Domain Admin alongside the ACL-abuse path in section 3. Document
#    both paths in your report; a defender who only closes one is still
#    exposed via the other.
# =====================================================================
Write-Host "[*] On WIN10 (after domain join), run:" -ForegroundColor Yellow
Write-Host '    net localgroup administrators GOADLITE\helpdesk01 /add' -ForegroundColor Yellow
Write-Host "[*] Then run scripts/win10-setup/simulate-admin-task.ps1 on WIN10 (as a domain admin," -ForegroundColor Yellow
Write-Host "    e.g. svc_backup) to create the scheduled task that caches its credentials there." -ForegroundColor Yellow

Write-Host "[+] Vulnerability injection complete." -ForegroundColor Green
Write-Host "    Summary of what was created:" -ForegroundColor Green
Write-Host "    - svc_sql       : Kerberoastable (SPN set; lab password supplied at runtime)"
Write-Host "    - svc_web       : AS-REP roastable (pre-auth disabled)"
Write-Host "    - asmith        : GenericAll over jdoe (standalone finding)"
Write-Host "    - HelpDesk grp  : GenericWrite + ForceChangePassword over svc_backup (Domain Admin)"
Write-Host "    - helpdesk01    : member of HelpDesk; add as local admin on WIN10 manually"
Write-Host "    - svc_backup    : confirmed DCSync-capable via Domain Admins membership (validated above);"
Write-Host "                      also cached on WIN10 via scheduled task - second path to DA"
