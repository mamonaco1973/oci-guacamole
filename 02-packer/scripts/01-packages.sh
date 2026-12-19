#!/bin/bash
# ==============================================================================
# 01-packages.sh: base packages and the AD client stack
# ------------------------------------------------------------------------------
# realmd + adcli do the join at boot; SSSD then serves identity and PAM.
# Snap goes: XRDP sessions and snaps fight over the session environment, and
# Firefox comes from Mozilla's apt repo instead (02-desktop.sh).
# ==============================================================================
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

# OCI's NAT gateway and many OCI paths are IPv4-only: keep apt on IPv4.
echo 'Acquire::ForceIPv4 "true";' > /etc/apt/apt.conf.d/99force-ipv4

# cloud-init's apt-daily can still hold the lock when Packer connects.
systemctl disable --now apt-daily.timer apt-daily-upgrade.timer \
  unattended-upgrades.service 2>/dev/null || true
for i in $(seq 1 30); do
  fuser /var/lib/dpkg/lock-frontend >/dev/null 2>&1 || break
  echo "waiting for the apt lock ($i/30)"
  sleep 10
done

# Removing snapd before it finishes seeding exits 10 and fails the build.
snap wait system seed.loaded
snap list 2>/dev/null | awk 'NR>1 {print $1}' | grep -v '^snapd$' |
  while read -r s; do snap remove --purge "$s" || true; done
apt-get purge -y snapd
printf 'Package: snapd\nPin: release *\nPin-Priority: -10\n' \
  > /etc/apt/preferences.d/nosnap.pref

apt-get update -y
apt-get install -y \
  curl jq less nano vim unzip \
  realmd adcli sssd-ad sssd-tools libnss-sss libpam-sss \
  oddjob oddjob-mkhomedir packagekit krb5-user
