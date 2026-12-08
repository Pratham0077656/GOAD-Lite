<#
.SYNOPSIS
    Promotes a clean Windows Server install to the Domain Controller for goadlite.local.
.NOTES
    Run on DC01 BEFORE it is domain-joined (it will create the domain).
    This script REBOOTS the machine as its final step — that's expected.
    Run as local Administrator.
#>

$DomainName   = "goadlite.local"
$NetBIOSName  = "GOADLITE"
$SafeModePwd  = Read-Host -AsSecureString "Enter DSRM (Directory Services Restore Mode) password"

Write-Host "[*] Installing AD Domain Services role..." -ForegroundColor Cyan
Install-WindowsFeature -Name AD-Domain-Services -IncludeManagementTools

Write-Host "[*] Promoting server and creating new forest '$DomainName'..." -ForegroundColor Cyan
Install-ADDSForest `
    -DomainName $DomainName `
    -DomainNetbiosName $NetBIOSName `
    -ForestMode "WinThreshold" `
    -DomainMode "Win2016" `
    -InstallDns:$true `
    -SafeModeAdministratorPassword $SafeModePwd `
    -Force:$true

# Machine reboots automatically after this completes.
# Log back in as GOADLITE\Administrator and proceed to 02-create-users-ous.ps1
