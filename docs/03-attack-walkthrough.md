# Attack Walkthrough

This is the narrative version of the scripts in `scripts/attacker/` — read this alongside them, and use it as the backbone of your written report or a recorded video walkthrough.

## Assumed starting position

You are a low-privilege domain user, `jdoe`, with credentials `LAB_USER_PASSWORD` — simulating a successfully phished employee or a foothold gained via some other initial-access vector that isn't the focus of this project.

## Phase 1 — Enumeration

**Goal:** map the domain's users, groups, computers, and (critically) ACL relationships without needing any special privileges — any authenticated domain user can query most of this by default.

Run `scripts/attacker/01-enumeration.sh`. This:
- Confirms SMB/LDAP access with NetExec.
- Dumps the full LDAP tree with `ldapdomaindump`.
- Flags accounts that are pre-flagged as Kerberoastable (SPN set) or AS-REP roastable (pre-auth disabled) directly via NetExec's LDAP modules — a fast way to triage before even touching BloodHound.
- Collects the full graph (users, groups, sessions, ACLs, group memberships) for BloodHound via `bloodhound-python`.

**Why this matters for the write-up:** this phase alone — using zero exploits, only default read access every domain user has — already reveals the two roastable accounts and the ACL chain. That's the point to hammer home in a report: *reconnaissance you can't prevent with ACLs alone is why least-privilege and tiering matter more than hiding the directory.*

## Phase 2 — Kerberoasting

**Goal:** turn knowledge of a vulnerable SPN account (`svc_sql`) into its plaintext password.

Run `scripts/attacker/02-kerberoasting.sh`. Impacket's `GetUserSPNs.py` requests a service ticket for `svc_sql` using `jdoe`'s ordinary authenticated session — no special rights needed, this is by design in Kerberos. The ticket's service portion is encrypted with a key derived from `svc_sql`'s password hash. Offline, Hashcat (`-m 13100`) brute-forces that encryption with a wordlist; because the lab password (`CRACKED_SVC_SQL_PASSWORD`) is a dictionary-word-plus-year-plus-symbol pattern, it cracks almost immediately.

**Real-world framing:** this is *the* most common initial AD privesc finding in actual engagements. Service accounts are created once, assigned a password, and then often never rotated or subjected to the same complexity/length policy as human accounts — because "nobody logs in interactively with it."

## Phase 3 — AS-REP Roasting

**Goal:** the same outcome as Kerberoasting (a crackable hash), but for an account where pre-authentication has been disabled — meaning you don't even need valid creds first, just the username.

Run `scripts/attacker/03-asrep-roasting.sh`. `GetNPUsers.py` requests an AS-REP for every username in a list with `-no-pass`; any account with `DONT_REQ_PREAUTH` set responds with a crackable blob. In this lab, that's `svc_web`.

**Real-world framing:** pre-auth gets disabled for legacy application compatibility reasons (some old protocols/clients don't support it) and the setting quietly stays long after the legacy app is gone.

## Phase 4 — BloodHound Path Analysis

Follow `scripts/attacker/04-bloodhound-analysis.md` in full. This is the phase that turns "I found two weak accounts" into "I found a complete, provable path to Domain Admin." The graph shows:

```
helpdesk01 --MemberOf--> HelpDesk (group) --GenericWrite--> svc_backup --MemberOf--> Domain Admins
asmith     --GenericAll--> jdoe
```

The second edge (`asmith -> jdoe`) is a smaller, separate finding worth noting in the report even though it doesn't reach Domain Admin on its own — in a real engagement, every live ACL edge gets documented because defenders need to fix the *pattern* (over-broad ACL grants), not just the one exploited path.

## Phase 5 — ACL Abuse (Path A to Domain Admin)

**Goal:** turn `helpdesk01`'s rights over `svc_backup` into actual control of that account.

Run `scripts/attacker/05-acl-abuse.sh`. Two techniques are shown, and — unlike a loose "GenericWrite lets you do anything" assumption — each relies on a specific, separately-granted right:
- **Shadow Credentials** (`certipy-ad shadow auto`) — uses the `GenericWrite` right to add an attacker-controlled key to the target's `msDS-KeyCredentialLink` attribute, then uses that key (via PKINIT) to request a TGT and recover the account's NT hash. Stealthier: doesn't change the account's password, so no disruption/detection via a password-reset event.
- **Direct password reset** (`bloodyAD ... set password`) — uses the explicit `ForceChangePassword` extended right granted in provisioning (plain `GenericWrite` does *not* grant this by itself — resetting a password over LDAP requires the `User-Force-Change-Password` control access right specifically). Simpler, but changes `svc_backup`'s password, which is disruptive/noisy in a real environment.

Either way, you now hold valid credentials for `svc_backup`, a Domain Admin. This is Path A — fully independent of Phase 6 below.

## Phase 6 — Lateral Movement + Credential Harvesting (Path B to Domain Admin)

Run `scripts/attacker/06-lateral-movement.sh` using `helpdesk01`'s local-admin rights on `WIN10`. This demonstrates `evil-winrm`, `psexec.py`, and `wmiexec.py` as three execution techniques with different OPSEC trade-offs (service creation vs. WMI vs. WinRM session), plus credential harvesting via `secretsdump.py` and NetExec's `lsassy` module.

This is **not a dead end**: `WIN10` runs a scheduled task (`scripts/win10-setup/simulate-admin-task.ps1`) that logs `svc_backup` in nightly, simulating the common real-world pattern of a privileged account used for routine host maintenance. Once local admin on `WIN10`, dumping LSASS recovers `svc_backup`'s credential material directly — reaching Domain Admin a second, independent way, with a different root cause (credential hygiene / privileged-account exposure on a lower-tier host) than Path A's ACL misconfiguration. Document both paths separately in your report; closing only one still leaves the environment exposed via the other.

## Phase 7 — DCSync

**Goal:** full domain compromise — extract every account's password hash, including `krbtgt`.

Before running this, **validate** (don't assume) that your credential actually has replication rights — the provisioning script (`03-inject-vulnerabilities.ps1`, section 4) runs `dsacls` against the domain naming context and confirms `Domain Admins` holds `Replicating Directory Changes` and `Replicating Directory Changes All`. Since `svc_backup` is a Domain Admins member, it inherits these by default in a fresh forest — but a hardened or previously-modified environment could have this delegated differently, so always check rather than assume DA implies DCSync rights.

Run `scripts/attacker/07-dcsync.sh`. With `svc_backup`'s validated replication rights (obtained via either Path A or Path B above), `secretsdump.py -just-dc-ntlm` performs a DCSync: it impersonates a Domain Controller and requests directory replication data from the real DC, which hands over the full NTDS.dit contents without ever touching the file on disk. This is identical to what two real DCs do to stay in sync — the attack abuses legitimate replication, which is exactly why it's so hard to prevent outright (see `04-remediation.md`).

With the `krbtgt` hash in hand, you can forge Golden Tickets for persistent, revocation-resistant access — the optional closing step shown in the script, useful if you want to add a red-team persistence angle to your write-up.

## What to capture at each phase for your report

- Terminal output/screenshot of each command and its result.
- The BloodHound graph screenshot (Phase 4) with the path highlighted.
- A timestamped list of "owned" credentials as you acquire them.
- Your own plain-English explanation of *why* each step worked — this is what separates "I followed a tutorial" from "I understand AD attack paths" in an interview.
