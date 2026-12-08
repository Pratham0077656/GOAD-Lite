# Stage 4: BloodHound Path Analysis

## Loading the data

1. Start Neo4j: `sudo neo4j console` (or `sudo neo4j start`).
2. Launch BloodHound (GUI) and connect to `bolt://localhost:7687` with the Neo4j credentials you set on first run.
3. Upload the collection output from Stage 1 (the SharpHound zip, or the bloodhound-python JSON files).

## Queries to run

**Find all Kerberoastable users:**
```cypher
MATCH (u:User {hasspn:true}) RETURN u.name, u.pwdlastset
```

**Find all AS-REP roastable users:**
```cypher
MATCH (u:User {dontreqpreauth:true}) RETURN u.name
```

**Shortest path from jdoe to Domain Admins:**
Use the built-in BloodHound query, or:
```cypher
MATCH (u:User {name:"JDOE@GOADLITE.LOCAL"}), (g:Group {name:"DOMAIN ADMINS@GOADLITE.LOCAL"}),
p = shortestPath((u)-[*1..]->(g))
RETURN p
```

**Find all ACL-based privesc edges (GenericAll/GenericWrite/WriteDACL/Owns/ForceChangePassword):**
```cypher
MATCH p = (n)-[:GenericAll|GenericWrite|WriteDacl|Owns|ForceChangePassword|AddMember|WriteOwner*1..]->(m:User)
RETURN p LIMIT 50
```

## What you should see

- `asmith` has a direct `GenericAll` edge to `jdoe` — a standalone finding; `jdoe` is a dead end, not a path to Tier 0. Report it separately.
- The `HELPDESK` group has **both** a `GenericWrite` edge and a `ForceChangePassword` edge to `svc_backup` (a member of Domain Admins) — the two rights are granted separately in provisioning because `GenericWrite` alone does not imply password-reset capability.
- `helpdesk01` is a member of `HELPDESK`, so Path A is:
  `helpdesk01 -[MemberOf]-> HELPDESK -[GenericWrite / ForceChangePassword]-> svc_backup -[MemberOf]-> Domain Admins`
- `helpdesk01` is also local admin on `WIN10` (a separate edge type, `AdminTo`), which is Path B — not visible as a direct line to Domain Admins in BloodHound's graph (BloodHound doesn't model the scheduled-task credential exposure), so call this one out manually in your report as a path BloodHound's default collection doesn't fully capture: "local admin + a privileged account's scheduled task on the same host" needs host-level inspection (LSASS/credential dumping), not just graph analysis.

Screenshot this graph for your report — it's the centerpiece visual that shows *why* the privilege escalation works, not just that it does.

## Mark owned nodes as you compromise them

As you crack/compromise `jdoe`, `svc_sql`, `svc_web`, `helpdesk01`, and eventually `svc_backup`, right-click each node in BloodHound and "Mark as Owned." This builds a visual compromise timeline across your screenshots — a nice touch for a portfolio writeup or interview walkthrough.

Proceed to `05-acl-abuse.sh` to execute the `helpdesk01 -> svc_backup` path.
