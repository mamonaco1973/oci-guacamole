#!/bin/bash
# ==============================================================================
# 03-xrdp.sh: XRDP with an Xfce session
# ==============================================================================
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

apt-get install -y xrdp
adduser xrdp ssl-cert # read the snakeoil key for TLS

# Every RDP login starts Xfce, whatever the user's own settings say.
cat > /etc/xrdp/startwm.sh <<'SH'
#!/bin/sh
if test -r /etc/profile; then
  . /etc/profile
fi
if test -r ~/.profile; then
  . ~/.profile
fi
exec startxfce4
SH
chmod 755 /etc/xrdp/startwm.sh
systemctl enable xrdp

# ------------------------------------------------------------------------------
# IPv6 off for good: with it on, xrdp-sesman listens on [::1]:3350 and xrdp,
# resolving localhost to 127.0.0.1, can't reach it on OCI's IPv4-only VNICs.
# ------------------------------------------------------------------------------
cat > /etc/sysctl.d/99-disable-ipv6.conf <<'SYSCTL'
net.ipv6.conf.all.disable_ipv6 = 1
net.ipv6.conf.default.disable_ipv6 = 1
SYSCTL

apt-get clean
