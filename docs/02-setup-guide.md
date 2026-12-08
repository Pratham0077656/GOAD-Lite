# Setup Guide

## 0. Prerequisites

- Hypervisor: **VirtualBox** (free) or **VMware Workstation Player** (free for personal use).
- ISOs:
  - Windows Server 2019 or 2022 **Evaluation** (180-day, free): https://www.microsoft.com/evalcenter/
  - Windows 10 Enterprise **Evaluation** (90-day, free), optional — skip to save RAM/disk and attack DC01 directly plus `svc_sql`/`svc_web` as your only targets.
  - Kali Linux **installer** image (not the live/desktop ISO) if you want a dedicated attacker VM, or use Kali via WSL2 on your host, or your host OS directly if it's Linux with the right tools installed.
- At least 12GB total system RAM recommended (works on 8GB if you don't run all three VMs simultaneously).

## 1. Create the isolated network first

**VirtualBox:**
```
File > Tools > Network Manager > Internal Networks (or just name a network "goadlite-net" when configuring each VM's adapter)
```
Set each VM's Network Adapter 1 to: **Attached to: Internal Network**, Name: `goadlite-net`.

**VMware Workstation:**
```
Edit > Virtual Network Editor > Add Network (e.g. VMnet2) > Host-only, uncheck "Use local DHCP service"
```
Attach each VM's network adapter to this VMnet.

## 2. Build DC01 (Domain Controller)

1. Create a new VM: 2 vCPU, 2GB RAM (can bump to 4GB if host allows), 20GB **dynamically allocated** disk.
2. Install Windows Server from ISO — choose **Server Core** (no Desktop Experience) at the install-type prompt. This alone saves ~1GB RAM and several GB of disk versus the GUI version.
3. After install, set a static IP via `sconfig` (option 8) or PowerShell:
   ```powershell
   New-NetIPAddress -InterfaceAlias "Ethernet" -IPAddress 10.10.10.10 -PrefixLength 24
   Set-DnsClientServerAddress -InterfaceAlias "Ethernet" -ServerAddresses 127.0.0.1
   ```
4. Rename the computer to `DC01` and reboot (`sconfig` option 2, or `Rename-Computer -NewName DC01 -Restart`).
5. Since this is Server Core, manage it remotely from another Windows machine using `Enable-PSRemoting` (run locally once) and then `Enter-PSSession -ComputerName 10.10.10.10` from your management box — or just work directly at the Server Core console; every script in this repo is plain PowerShell and runs fine there.
6. Copy `scripts/dc-setup/01-install-adds.ps1` to the VM (shared folder, or retype it — it's short) and run it. **It will reboot the VM as the final step of forest creation.**
7. After reboot, log back in as `GOADLITE\Administrator` and run `scripts/dc-setup/02-create-users-ous.ps1`.
8. Run `scripts/dc-setup/03-inject-vulnerabilities.ps1` — this creates the Kerberoastable/AS-REP-roastable accounts and the ACL misconfiguration.

## 3. Build WIN10 (optional but recommended for lateral movement)

1. Create a new VM: 2 vCPU, 2GB RAM, 15GB dynamic disk, attached to the same internal network.
2. Install Windows 10, set a static IP (10.10.10.20) and DNS server (10.10.10.10) via Network Settings.
3. Run `scripts/win10-setup/join-domain.ps1` (edit the domain admin credential prompt as needed) to join `goadlite.local`.
4. From an elevated local session on WIN10 (after domain join), add `helpdesk01` to the local Administrators group:
   ```
   net localgroup administrators GOADLITE\helpdesk01 /add
   ```
5. Still on WIN10, log in once as a domain admin (`svc_backup` itself, or `GOADLITE\Administrator` and supply `svc_backup`'s credential when prompted) and run `scripts/win10-setup/simulate-admin-task.ps1`. This creates the nightly scheduled task that gives the lateral-movement scenario in Phase 6 of the attack walkthrough an actual payoff — without it, `helpdesk01`'s local admin rights are a dead end with nothing to harvest.
6. Trigger the task once so a credential actually lands in LSASS, rather than waiting for 3 AM:
   ```
   Start-ScheduledTask -TaskName "Nightly Backup Status Check"
   ```

**Skipping WIN10 to save resources:** the ACL-abuse path to Domain Admin (Kerberoasting → AS-REP roasting → ACL abuse → DCSync) still works with just DC01. You'll lose the lateral-movement-plus-credential-harvesting path (Path B in `docs/01-architecture.md`), which you can note as "designed and documented but not built" in your report if resources are tight.

## 4. Build the attacker box

**Option A — dedicated Kali VM:** 2 vCPU, 2GB RAM, 10GB dynamic disk, same internal network, static IP 10.10.10.50. Use the Kali **installer** ISO (not live) and choose a minimal/no-GUI install if disk is tight, or the standard install if you have the full 10GB.

**Option B — Kali via WSL2 on a Windows host (saves a whole VM):**
```powershell
wsl --install -d kali-linux
```
Then bridge WSL2 networking to reach the internal network — this requires extra steps (WSL2 uses NAT by default); for simplicity, Option A or Option C is usually easier for a lab like this.

**Option C — tools directly on a Linux host:** if your physical/host machine is already Linux, just install the tools listed below directly and add a network adapter/route to the internal network, no attacker VM needed at all.

### Tools to install on the attacker box

```bash
sudo apt update
sudo apt install -y bloodhound neo4j python3-pip hashcat
pip3 install impacket bloodyad ldapdomaindump certipy-ad --break-system-packages
# NetExec (nxc) - actively maintained CrackMapExec successor
pip3 install netexec --break-system-packages
# SharpHound ingestor (run this FROM a domain-joined Windows box or via the .exe through a Windows binary runner)
```

## 5. Verify connectivity

From the attacker box:
```bash
ping 10.10.10.10
nxc smb 10.10.10.10
```
You should get a response identifying `DC01` / `GOADLITE`. If not, double check all three VMs' adapters are on the same internal/host-only network and that Windows Firewall on DC01 allows ICMP (Server Core: `New-NetFirewallRule -DisplayName "Allow ICMP" -Protocol ICMPv4 -Action Allow` if needed).

## 6. Snapshot everything

Once DC01, WIN10, and the attacker box are all configured and verified, **take a snapshot of each VM**. This is the single most valuable step for a portfolio project — after you DCSync and dump the domain, you'll want to reset to "clean compromised state" and re-run scenarios for screenshots/video without rebuilding from scratch.

You're ready for `docs/03-attack-walkthrough.md`.
