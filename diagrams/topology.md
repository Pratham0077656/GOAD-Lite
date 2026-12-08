# Network Topology (ASCII)

```
                    Isolated Internal/Host-Only Network
                            10.10.10.0/24
                                  │
        ┌─────────────────────────┼─────────────────────────┐
        │                         │                         │
   ┌────▼─────────┐       ┌───────▼───────┐         ┌───────▼───────┐
   │    DC01      │       │     WIN10      │         │   Attacker    │
   │ 10.10.10.10  │       │  10.10.10.20   │         │  10.10.10.50  │
   │ Server Core  │◄─────►│ Windows 10     │◄───────►│ Kali/Linux    │
   │ 2GB RAM      │  auth │ domain-joined  │  attack │ 2GB RAM       │
   │ 20GB disk    │       │ 2GB RAM        │         │ 10GB disk     │
   │              │       │ 15GB disk      │         │               │
   │ AD DS + DNS  │       │ helpdesk01 =   │         │ BloodHound    │
   │ goadlite.local│      │ local admin    │         │ Impacket      │
   └──────▲───────┘       └────────────────┘         │ NetExec       │
          │                                           │ Hashcat       │
          └───────────────────attack─────────────────►│ certipy-ad    │
                                                        │ bloodyAD      │
                                                        └───────────────┘
```

**Total footprint:** ~6GB RAM active, ~45GB disk allocated (dynamic disks use less until filled).

See `docs/01-architecture.md` for the OU/user design layered on top of this network.
