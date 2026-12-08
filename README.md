# GOAD-lite: A Minimal Active Directory Attack & Defense Lab

A scaled-down, manually-built alternative to [GOAD](https://github.com/Orange-Cyberdefense/GOAD) designed to run on **8–12 GB RAM** and **30–40 GB free disk**. Same attack techniques as a full enterprise AD assessment — Kerberoasting, AS-REP Roasting, ACL abuse, lateral movement, and DCSync — in a footprint small enough for a laptop.

This is a self-contained portfolio project: build it, break it, document it, fix it.

## Why this exists

Full GOAD deploys a multi-forest environment with 5–6 VMs and typically wants 32GB+ RAM. This project strips that down to a single domain, 2–3 VMs, and manually-scripted (not Vagrant/Ansible-automated) provisioning — so you understand *exactly* what each misconfiguration is and why it's exploitable, rather than inheriting a black-box environment.

## What's in this repo

```
GOAD-lite/
├── README.md                          <- you are here
├── docs/
│   ├── 01-architecture.md             <- lab topology, VM specs, network design
│   ├── 02-setup-guide.md              <- step-by-step build instructions
│   ├── 03-attack-walkthrough.md       <- full attack chain narrative
│   ├── 04-remediation.md              <- defensive controls mapped to each attack
│   └── pentest-report-template.md     <- mock professional report you fill in
├── scripts/
│   ├── dc-setup/
│   │   ├── 01-install-adds.ps1        <- promotes server to Domain Controller
│   │   ├── 02-create-users-ous.ps1    <- builds OUs, groups, and fake users
│   │   └── 03-inject-vulnerabilities.ps1  <- creates the intentional misconfigs
│   ├── win10-setup/
│   │   └── join-domain.ps1            <- joins workstation to the domain
│   └── attacker/
│       ├── 01-enumeration.sh          <- SharpHound/BloodHound, nxc, ldapdomaindump
│       ├── 02-kerberoasting.sh        <- GetUserSPNs.py + Hashcat
│       ├── 03-asrep-roasting.sh       <- GetNPUsers.py + Hashcat
│       ├── 04-bloodhound-analysis.md  <- Cypher queries + path-finding guide
│       ├── 05-acl-abuse.sh            <- bloodyAD / PowerView ACL exploitation
│       ├── 06-lateral-movement.sh     <- evil-winrm, psexec.py, wmiexec.py
│       └── 07-dcsync.sh               <- secretsdump.py DCSync
└── diagrams/
    └── topology.md                    <- ASCII network diagram
```

## Resource footprint

| VM | Role | RAM | Disk (dynamic) |
|---|---|---|---|
| DC01 | Domain Controller (Server Core) | 2 GB | 20 GB |
| WIN10 | Domain-joined workstation | 2 GB | 15 GB |
| Attacker | Kali (minimal) or host OS | 2 GB | 10 GB |

Total active: ~6 GB RAM. On an 8GB host, run DC01 + attacker first, bring up WIN10 only for the lateral-movement phase.

## Quick start

1. Read `docs/01-architecture.md` for the topology.
2. Follow `docs/02-setup-guide.md` to build the VMs and run the provisioning scripts.
3. Follow `docs/03-attack-walkthrough.md` to execute the full attack chain.
4. Fill in `docs/pentest-report-template.md` as you go — this becomes your portfolio deliverable.
5. Review `docs/04-remediation.md` and write up how you'd fix each finding.

## Resume bullet this project supports

> Built a scaled-down multi-tier Active Directory lab from manually-scripted provisioning (no pre-built automation); mapped privilege escalation paths with BloodHound and executed Kerberoasting, AS-REP Roasting, ACL abuse, and DCSync attacks to achieve Domain Admin; documented 8+ remediation controls in a formal pentest report.

## Legal / ethical note

Every technique here is executed against infrastructure you build and own, in an isolated virtual network with no route to the internet or to any system you don't control. Do not point any of these tools or techniques at systems you do not have explicit written authorization to test.
