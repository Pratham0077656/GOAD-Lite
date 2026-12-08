<#
.SYNOPSIS
    Builds the OU structure, groups, and user accounts for the goadlite.local lab.
.NOTES
    Run on DC01 AFTER forest promotion (01-install-adds.ps1) and reboot.
    Run as GOADLITE\Administrator.
#>

Import-Module ActiveDirectory

$DomainDN = (Get-ADDomain).DistinguishedName   # DC=goadlite,DC=local

# --- A default lab password for every account below. Change per-account later if you want. ---
# NOTE: svc_sql is deliberately set to a WEAK password later in 03-inject-vulnerabilities.ps1
# so it's crackable — that's intentional, not an oversight.
$DefaultPwd = Read-Host "Enter a disposable lab password for the initial accounts" -AsSecureString

Write-Host "[*] Creating OU structure..." -ForegroundColor Cyan
$ous = @("Admins", "ServiceAccounts", "Staff", "Workstations")
foreach ($ou in $ous) {
    New-ADOrganizationalUnit -Name $ou -Path $DomainDN -ProtectedFromAccidentalDeletion $false -ErrorAction SilentlyContinue
}

Write-Host "[*] Creating groups..." -ForegroundColor Cyan
New-ADGroup -Name "Backup Operators Custom" -GroupScope Global -Path "OU=Admins,$DomainDN" -ErrorAction SilentlyContinue
New-ADGroup -Name "HelpDesk" -GroupScope Global -Path "OU=Staff,$DomainDN" -ErrorAction SilentlyContinue

Write-Host "[*] Creating users..." -ForegroundColor Cyan

# --- Domain Admin target account ---
New-ADUser -Name "svc_backup" `
    -SamAccountName "svc_backup" `
    -UserPrincipalName "svc_backup@goadlite.local" `
    -Path "OU=Admins,$DomainDN" `
    -AccountPassword $DefaultPwd `
    -Enabled $true `
    -PasswordNeverExpires $true `
    -Description "Backup service account - ultimate target"
Add-ADGroupMember -Identity "Domain Admins" -Members "svc_backup"

# --- Service accounts (vulnerabilities injected in next script) ---
New-ADUser -Name "svc_sql" `
    -SamAccountName "svc_sql" `
    -UserPrincipalName "svc_sql@goadlite.local" `
    -Path "OU=ServiceAccounts,$DomainDN" `
    -AccountPassword $DefaultPwd `
    -Enabled $true `
    -PasswordNeverExpires $true `
    -Description "SQL service account"

New-ADUser -Name "svc_web" `
    -SamAccountName "svc_web" `
    -UserPrincipalName "svc_web@goadlite.local" `
    -Path "OU=ServiceAccounts,$DomainDN" `
    -AccountPassword $DefaultPwd `
    -Enabled $true `
    -PasswordNeverExpires $true `
    -Description "Web service account"

# --- Staff / foothold users ---
New-ADUser -Name "jdoe" `
    -SamAccountName "jdoe" `
    -UserPrincipalName "jdoe@goadlite.local" `
    -Path "OU=Staff,$DomainDN" `
    -AccountPassword $DefaultPwd `
    -Enabled $true `
    -Description "Low-privilege standard user - simulated initial foothold"

New-ADUser -Name "asmith" `
    -SamAccountName "asmith" `
    -UserPrincipalName "asmith@goadlite.local" `
    -Path "OU=Staff,$DomainDN" `
    -AccountPassword $DefaultPwd `
    -Enabled $true `
    -Description "Staff user - holds ACL rights used in privesc chain"

New-ADUser -Name "helpdesk01" `
    -SamAccountName "helpdesk01" `
    -UserPrincipalName "helpdesk01@goadlite.local" `
    -Path "OU=Staff,$DomainDN" `
    -AccountPassword $DefaultPwd `
    -Enabled $true `
    -Description "Help desk account - local admin on workstations only"
Add-ADGroupMember -Identity "HelpDesk" -Members "helpdesk01"

# --- A few filler users so BloodHound/enumeration output doesn't look suspiciously sparse ---
$fillerNames = @("bwayne","ckent","dprince","pparker","twayne")
foreach ($name in $fillerNames) {
    New-ADUser -Name $name -SamAccountName $name -UserPrincipalName "$name@goadlite.local" `
        -Path "OU=Staff,$DomainDN" -AccountPassword $DefaultPwd -Enabled $true `
        -Description "Filler account" -ErrorAction SilentlyContinue
}

Write-Host "[+] Users and OUs created. Proceed to 03-inject-vulnerabilities.ps1" -ForegroundColor Green
