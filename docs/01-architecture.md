# Architecture

## Topology

```
                         ┌─────────────────────────────┐
                         │   Host-Only / Internal Net   │
                         │        10.10.10.0/24         │
                         └──────────────┬───────────────┘
                                        │
        ┌───────────────────┬──────────┴──────────┬───────────────────┐
        │                   │                     │                   │
   ┌────▼─────┐       ┌─────▼─────┐         ┌─────▼─────┐             │
   │   DC01   │       │  WIN10    │         │  Kali /   │             │
   │ 10.10.10.10     │ 10.10.10.20│         │ Attacker  │             │
   │ Server Core     │ Windows 10 │         │10.10.10.50│             │
   │ 2 vCPU / 2GB    │ 2 vCPU/2GB │         │2 vCPU/2GB │             │
   │ 20GB disk       │ 15GB disk  │         │10GB disk  │             │
   │                 │            │         │           │             │
   │ goadlite.local  │ Domain-    │         │ BloodHound│             │
   │ AD DS, DNS      │ joined     │         │ Impacket  │             │
   │                 │ workstation│         │ NetExec   │             │
   └─────────────────┘            │         │ Hashcat   │             │
                                   │         │ Rubeus*   │             │
                                   │         └───────────┘             │
                                                                        │
                                          (*via Windows attack box,     │
                                           optional — see notes)        │
```

## Why host-only / internal networking

The lab network must have **no route to the internet and no bridge to your home/corp LAN**. Use:
- **VirtualBox:** "Internal Network" mode (not NAT, not Bridged) for all three VMs on the same internal network name.
- **VMware Workstation:** a custom "Host-only" vnet (e.g., VMnet2) with DHCP disabled; assign static IPs manually.

This keeps the intentionally-vulnerable domain fully isolated.

## Domain details

| Setting | Value |
|---|---|
| Forest / Domain name | `goadlite.local` |
| NetBIOS name | `GOADLITE` |
| Functional level | Windows Server 2016 (deliberately not the newest — mirrors real-world lag in AD upgrades) |
| DC hostname | `DC01` |
| DC static IP | `10.10.10.10` |
| DNS | DC01 itself (installed with AD DS) |

## OU / user design

```
goadlite.local
├── OU=Admins
│   └── svc_backup (Domain Admin — our ultimate target credential)
├── OU=ServiceAccounts
│   ├── svc_sql       <- Kerberoastable (SPN set, weak password)
│   └── svc_web       <- AS-REP roastable (preauth disabled)
├── OU=Staff
│   ├── jdoe          <- low-priv standard user (initial foothold)
│   ├── asmith        <- has GenericAll over jdoe (ACL abuse path)
│   └── helpdesk01     <- local admin on WIN10, not domain-wide
└── OU=Workstations
    └── WIN10 (computer object)
```

## Attack path this design supports

This lab has **two independent paths to Domain Admin**, plus one standalone finding that doesn't chain anywhere. Documenting them as separate findings (rather than one linear story) is intentional and more realistic — real environments usually have more than one live privesc path at once.

**Finding (standalone, no further chain):** `asmith` holds `GenericAll` over `jdoe`, a standard user. Worth reporting on its own as evidence of ACL sprawl, even though it doesn't reach Tier 0.

**Path A — ACL abuse:**
1. Foothold as `jdoe` (simulated phished low-priv user).
2. Kerberoast `svc_sql` → crack offline → confirms general account hygiene gap.
3. AS-REP roast `svc_web` as a parallel credential-access technique.
4. BloodHound reveals the `HelpDesk` group (member: `helpdesk01`) holds `GenericWrite` **and** the explicit `ForceChangePassword` extended right over `svc_backup` (Domain Admin). Both rights are granted explicitly in the provisioning script — `GenericWrite` alone does not grant password-reset capability over LDAP; that specifically requires the `User-Force-Change-Password` control access right, so it's granted separately rather than assumed.
5. Abuse the ACL: reset `svc_backup`'s password directly (using the `ForceChangePassword` right), or add a Shadow Credential (using the `GenericWrite` right on `msDS-KeyCredentialLink`) for a stealthier, non-disruptive alternative.

**Path B — Lateral movement + credential harvesting:**
1. `helpdesk01` has local admin rights on `WIN10` (a workstation-tier right, not domain-wide).
2. `WIN10` runs a scheduled task that logs `svc_backup` in nightly (simulating a common real pattern: a privileged account used for routine maintenance on a lower-tier box), leaving its credential material in LSASS.
3. An attacker who compromises `WIN10` via `helpdesk01`'s local admin rights can dump LSASS and recover `svc_backup`'s credentials directly — a second, independent route to Domain Admin that doesn't depend on the ACL misconfiguration at all.

**Final step (either path):**
`svc_backup`'s Domain Admin group membership grants it `Replicating Directory Changes` and `Replicating Directory Changes All` on the domain by default (inherited from the domain root ACL in a fresh forest — validated explicitly in the provisioning script rather than assumed). DCSync via `secretsdump.py` dumps `NTDS.dit` hashes for full domain compromise.

See `docs/03-attack-walkthrough.md` for the exact commands at each stage.
