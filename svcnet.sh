#!/usr/bin/env bash
# MikroTik MikroTrick triage - capture evidence, detect rogue accounts, prep upgrade
# Usage: ./mikrotik_triage.sh <router_ip> <admin_user>
set -euo pipefail

ROUTER="${1:?Router IP required}"
ADMIN="${2:?Admin username required}"
OUTDIR="mikrotik_evidence_${ROUTER}_$(date +%Y%m%d_%H%M%S)"
mkdir -p "$OUTDIR"

echo "[*] Capturing device state from ${ROUTER} -> ${OUTDIR}/"

# Full config export and key state dumps - capture BEFORE any reboot/upgrade
ssh "${ADMIN}@${ROUTER}" '/export show-sensitive'                    > "$OUTDIR/config_export.rsc"
ssh "${ADMIN}@${ROUTER}" '/system resource print; /system package print' > "$OUTDIR/version.txt"
ssh "${ADMIN}@${ROUTER}" '/user print detail'                        > "$OUTDIR/users.txt"
ssh "${ADMIN}@${ROUTER}" '/user ssh-keys print detail'               > "$OUTDIR/ssh_keys.txt"
ssh "${ADMIN}@${ROUTER}" '/system scheduler print detail'            > "$OUTDIR/scheduler.txt"
ssh "${ADMIN}@${ROUTER}" '/system script print detail'               > "$OUTDIR/scripts.txt"
ssh "${ADMIN}@${ROUTER}" '/ip firewall filter print; /ip firewall nat print; /ip proxy print' > "$OUTDIR/firewall.txt"
ssh "${ADMIN}@${ROUTER}" '/log print'                                > "$OUTDIR/device_log.txt"
ssh "${ADMIN}@${ROUTER}" '/file print'                               > "$OUTDIR/files.txt"

echo "[*] Checking for MikroTrick indicators..."

# Indicator 1: rogue '-2' account (or any dash-prefixed username)
if grep -Eq 'name="?-[0-9]' "$OUTDIR/users.txt"; then
  echo "[!!!] CRITICAL: dash-prefixed user account found (MikroTrick artifact):"
  grep -E 'name="?-[0-9]' "$OUTDIR/users.txt"
fi

# Indicator 2: SSH keys on accounts that shouldn't have them
echo "[*] SSH keys present (verify each against your records):"
grep -v '^$' "$OUTDIR/ssh_keys.txt" || echo "    none"

# Indicator 3: scheduled jobs / scripts fetching remote content
if grep -Ei 'fetch|http://|https://|/tool fetch' "$OUTDIR/scheduler.txt" "$OUTDIR/scripts.txt" 2>/dev/null; then
  echo "[!!] WARNING: scheduler/script fetches remote content - review above"
fi

# Version check against patched releases
VER=$(grep -oE 'version: [0-9]+\.[0-9]+(\.[0-9]+)?' "$OUTDIR/version.txt" | head -1 | awk '{print $2}')
echo "[*] Running RouterOS version: ${VER:-unknown}"

cat <<'EOF'

[+] NEXT STEPS - UPGRADE IMMEDIATELY to a patched release:
    v7 current track : 7.24.2
    v7 long-term     : 7.23.5
    v6 long-term     : 6.49.21

    On the device (after evidence capture):
      /system package update set channel=upgrade
      /system package update check-for-updates
      /system package update install

    Or download the .npk from https://mikrotik.com/download and upload + reboot.
EOF

echo "[*] Evidence bundle written to ${OUTDIR}/ - retain for IR before rebooting."

