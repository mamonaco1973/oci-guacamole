#!/bin/bash
# ==============================================================================
# xfce.sh: join the Xfce desktop host to the mini-AD (cloud-init, once)
# ------------------------------------------------------------------------------
# The image (02-packer) already has Xfce, XRDP and the SSSD/realmd packages;
# this does only the per-machine part. realmd joins the domain (computer
# object + keytab) and SSSD becomes the identity/auth provider over
# Kerberos. POSIX UIDs come from AD (ldap_id_mapping = False). Users reach
# the host only through Guacamole, over RDP (XRDP) or SSH, with their AD
# password either way.
# ==============================================================================
set -euo pipefail
exec > >(tee -a /root/userdata.log | logger -t user-data -s 2>/dev/console) 2>&1
trap 'echo "ERROR at line $LINENO"; exit 1' ERR
echo "xfce user-data start ($(date -Is))"

# The image persists IPv6-off in sysctl.d; apply it now too (first boot).
sysctl --system >/dev/null

# OCI's Ubuntu image rejects all inbound but SSH in iptables. Open RDP to
# the VCN (the NSG narrows it to Guacamole).
iptables -I INPUT -p tcp -s 10.0.0.0/24 --dport 3389 -j ACCEPT
netfilter-persistent save || true

# ------------------------------------------------------------------------------
# Wait for the DC: DNS answering for the domain is not enough, Kerberos takes
# longer after the DC's post-setup reboot. kinit proves the whole stack.
# ------------------------------------------------------------------------------
ADMIN_PASSWORD='${admin_password}'
for i in $(seq 1 60); do
  if echo "$ADMIN_PASSWORD" | kinit "Admin@${realm}" >/dev/null 2>&1; then
    break
  fi
  [ "$i" -eq 60 ] && { echo "DC Kerberos never answered"; exit 1; }
  echo "waiting for DC Kerberos ($i/60)"
  sleep 15
done
kdestroy || true
echo "DC Kerberos ready ($(date -Is))"

# ------------------------------------------------------------------------------
# Join with SSSD (realmd's default client software); retry, LDAP and SMB on
# the DC can lag Kerberos.
# ------------------------------------------------------------------------------
for i in $(seq 1 10); do
  if echo "$ADMIN_PASSWORD" | realm join -U Admin "${domain_fqdn}" --verbose; then
    break
  fi
  [ "$i" -eq 10 ] && exit 1
  echo "realm join failed ($i/10); retrying"
  sleep 30
done

# ------------------------------------------------------------------------------
# SSSD tweaks:
#   - short login names (jsmith, not jsmith@domain)
#   - POSIX mapping: read uidNumber/gidNumber from AD
#   - home under /home/<user>
#   - go back online a minute after a boot-time DC hiccup, not 5 minutes
# ------------------------------------------------------------------------------
sed -i 's/use_fully_qualified_names = True/use_fully_qualified_names = False/' /etc/sssd/sssd.conf
sed -i 's/ldap_id_mapping = True/ldap_id_mapping = False/'                     /etc/sssd/sssd.conf
sed -i 's|fallback_homedir = /home/%u@%d|fallback_homedir = /home/%u|'         /etc/sssd/sssd.conf
sed -i '/^\[domain\//a offline_timeout = 60' /etc/sssd/sssd.conf

# SSSD's AD provider enforces AD logon rights (GPO access control) by PAM
# service name and denies services it has no mapping for. sshd maps to
# "remote interactive" out of the box; XRDP's service does not, so desktop
# logins fail the account check after a correct password. Map it like sshd.
sed -i '/^access_provider = ad/a ad_gpo_map_remote_interactive = +xrdp-sesman' /etc/sssd/sssd.conf

pam-auth-update --enable mkhomedir
sed -i 's/^\(\s*HOME_MODE\s*\)[0-9]\+/\10700/' /etc/login.defs
systemctl restart sssd

# ------------------------------------------------------------------------------
# Passwordless sudo for the linux-admins domain group
# ------------------------------------------------------------------------------
echo "%linux-admins ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/10-linux-admins
chmod 440 /etc/sudoers.d/10-linux-admins

# ------------------------------------------------------------------------------
# SSH password logins: Guacamole's SSH connection passes the user's AD
# password through. Ubuntu's cloud image turns password auth off in
# 60-cloudimg-settings.conf; sshd takes the first value it reads, so a file
# that sorts earlier wins. Port 22 admits only Guacamole and the bastion.
# ------------------------------------------------------------------------------
cat > /etc/ssh/sshd_config.d/10-guacamole-password-auth.conf <<'SSHD'
PasswordAuthentication yes
KbdInteractiveAuthentication yes
SSHD
systemctl restart ssh

# Sanity: resolve the demo users (non-fatal).
for u in jsmith rpatel akumar edavis; do
  if id "$u" >/dev/null 2>&1; then echo "OK resolve: $u ($(id -u "$u"))"; else echo "WARN unresolved: $u"; fi
done
echo "xfce user-data done ($(date -Is))"
