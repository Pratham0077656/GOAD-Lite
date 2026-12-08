# Remediation: Controls Mapped to Each Finding

A pentest report is only half the attack — this is the half that actually gets you hired. Each control below maps directly to a technique demonstrated in `03-attack-walkthrough.md`.

## 1. Kerberoasting → Managed Service Accounts

**Finding:** `svc_sql` had an SPN set directly on a standard user account with a weak, static password.
**Control:** Migrate service accounts to **Group Managed Service Accounts (gMSA)**. gMSAs use 120-character random passwords rotated automatically every 30 days by default, and the password is never known to any human, eliminating the weak-password/offline-cracking risk entirely.
```powershell
New-ADServiceAccount -Name "svc_sql_gmsa" -DNSHostName "dc01.goadlite.local" -PrincipalsAllowedToRetrieveManagedPassword "SQL01$"
```
Where gMSA migration isn't immediately feasible, enforce a password policy of 25+ random characters for any account with an SPN, and rotate on a schedule.

## 2. AS-REP Roasting → Pre-Auth Enforcement

**Finding:** `svc_web` had `DONT_REQ_PREAUTH` set.
**Control:** Audit for and remove this flag domain-wide unless a specific, documented legacy-compatibility reason exists:
```powershell
Get-ADUser -Filter {DoesNotRequirePreAuth -eq $true} -Properties DoesNotRequirePreAuth
Set-ADAccountControl -Identity "svc_web" -DoesNotRequirePreAuth $false
```
Add this check to a recurring (e.g., monthly) AD hygiene script so new instances are caught quickly.

## 3. ACL Sprawl → Least-Privilege Delegation Review

**Finding:** The `HelpDesk` group held `GenericWrite` over a Domain Admin account (`svc_backup`), and `asmith` held `GenericAll` over another user — both far broader than the "reset passwords for standard users" task they were likely granted for.
**Control:**
- Run BloodHound **defensively** on a schedule to catch dangerous ACL edges before an attacker does (`Cypher` query: find any non-Tier-0 principal with write-type rights over a Tier-0 object).
- Replace broad `GenericAll`/`GenericWrite` grants with scoped delegation via the Delegation of Control Wizard, granting only the specific properties needed (e.g., just `Reset Password`, not full object control).
- Never grant helpdesk-tier groups any rights, direct or inherited, over Tier-0 (Domain Admin-equivalent) accounts.

## 4. No Tiered Administration Model

**Finding:** Help desk and standard staff accounts exist in the same flat OU structure as Domain Admin-equivalent service accounts, with no enforced separation.
**Control:** Implement Microsoft's **Tier Model** (Tier 0: DCs/DA accounts, Tier 1: servers, Tier 2: workstations/end users). Tier 0 credentials should never be used to log into, or be exposed to, Tier 1/2 systems. Enforce with Authentication Policies/Silos in modern AD.

## 5. DCSync Exposure → Restrict Replication Rights

**Finding:** Any account with Domain Admin rights (or directly-granted replication rights) can perform a DCSync and extract every credential in the domain, including `krbtgt`.
**Control:**
- Audit `Replicating Directory Changes` and `Replicating Directory Changes All` permissions domain-wide — these should only ever be held by actual Domain Controllers and explicitly-approved break-glass accounts:
```powershell
dsacls "DC=goadlite,DC=local" | findstr "Replicating"
```
- Put Tier-0 accounts in the built-in **Protected Users** group, which disables NTLM, disables delegation, and shortens Kerberos ticket lifetimes for them — reducing the blast radius even if a DCSync occurs.
- Enable DCSync-specific alerting (Microsoft Defender for Identity, or SIEM detections on Event ID 4662 with the replication GUIDs) — DCSync traffic from a non-DC source IP is a near-certain compromise indicator.

## 6. Local Admin Rights Granted Too Broadly + Tier-0 Credential Exposure on Tier-2 Hosts

**Finding:** `helpdesk01` had standing local-admin rights on a workstation, AND that same workstation ran a scheduled task authenticating as `svc_backup` (a Domain Admin-equivalent account). This combination let an attacker with only workstation-tier local admin rights recover a Tier-0 credential straight out of LSASS — a second, fully independent path to Domain Admin alongside the ACL misconfiguration in Finding 3.
**Control:**
- Replace standing local-admin group membership with **LAPS (Windows Local Administrator Password Solution)** for break-glass local admin needs, and/or **Just-In-Time (JIT) elevation** via PAM/PIM tooling, so no account holds local admin 24/7.
- **Never run scheduled tasks, services, or interactive/RDP sessions as a Tier-0 account on a Tier-1/Tier-2 host.** This is the core violation of the tiering model (see Finding 4) and is exactly how real-world Domain Admin compromises happen even in environments with otherwise-clean ACLs — the credential doesn't need to be stolen from AD at all if it's sitting in memory on a workstation.
- Enable **Credential Guard** on workstations to make LSASS credential extraction significantly harder even when local admin is obtained.
- Audit scheduled tasks and services domain-wide for any configured to run as a privileged account (`Get-ScheduledTask | Where-Object {$_.Principal.UserId -like "*admin*" -or $_.Principal.UserId -like "*svc_*"}` as a starting filter), and migrate them to a scoped service account or gMSA with only the rights that specific task needs.

## 7. Weak Password Policy

**Finding:** The default lab password pattern (and `svc_sql`'s especially) would fail against any reasonable complexity+length policy, yet nothing in AD enforced better.
**Control:** Enforce a **fine-grained password policy (FGPP)** for service accounts separate from human users, requiring 20+ characters, and deploy **Azure AD Password Protection** (works on-prem too) to block dictionary-based and organization-specific banned passwords.

## 8. No Credential-Theft Detection

**Finding:** None of the attack phases in this lab would have triggered any alert in a default AD deployment — Kerberoasting, AS-REP Roasting, and DCSync all abuse legitimate protocol behavior.
**Control:** Deploy **Microsoft Defender for Identity** (or an equivalent, e.g., open-source **DeepBlueCLI** / Splunk ES content packs) which specifically detects:
- Abnormal volume of TGS requests for different SPNs from one source (Kerberoasting pattern)
- AS-REQ without pre-auth from unusual sources (AS-REP Roasting pattern)
- DCSync-style replication requests from non-DC IPs

## 9. (Bonus) Golden Ticket Persistence Risk

**Finding:** Once `krbtgt`'s hash is dumped via DCSync, an attacker can forge tickets that remain valid until the password is rotated **twice**.
**Control:** After any confirmed or suspected DCSync/credential-dumping event, rotate the `krbtgt` password **twice**, with at least a few hours between rotations (scripted via Microsoft's published `New-KrbtgtKeys.ps1` or equivalent), not just once.

---

### Summary table for your report

| # | Finding | Severity | Control |
|---|---|---|---|
| 1 | Kerberoastable service account | High | Migrate to gMSA |
| 2 | AS-REP roastable account | High | Remove `DONT_REQ_PREAUTH` |
| 3 | Excessive ACL grants (GenericAll/GenericWrite) | Critical | Scoped delegation, remove broad grants |
| 4 | No tiered admin model | High | Implement Tier 0/1/2 separation |
| 5 | Unrestricted DCSync rights | Critical | Audit replication perms, Protected Users group |
| 6 | Local admin + Tier-0 credential exposure on Tier-2 host | Critical | LAPS / JIT elevation + stop running Tier-0 tasks on Tier-2 hosts |
| 7 | Weak password policy | Medium | FGPP + password-blocklist tooling |
| 8 | No credential-theft detection | High | Defender for Identity / SIEM detections |
| 9 | krbtgt rotation hygiene | Medium | Double krbtgt reset post-incident |
