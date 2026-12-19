#!/bin/bash
# ==============================================================================
# 02-desktop.sh: Xubuntu's minimal Xfce session and Firefox
# ------------------------------------------------------------------------------
# xubuntu-desktop-minimal is Xfce with Xubuntu's defaults and nothing else:
# no office suite, mail or media apps. Firefox comes from Mozilla's apt repo,
# because Ubuntu's firefox package is only a wrapper that installs the snap.
# ==============================================================================
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

apt-get install -y xubuntu-desktop-minimal xfce4-terminal xclip

update-alternatives --install /usr/bin/x-terminal-emulator \
  x-terminal-emulator /usr/bin/xfce4-terminal 50

# ------------------------------------------------------------------------------
# Firefox from packages.mozilla.org, pinned above Ubuntu's snap wrapper
# ------------------------------------------------------------------------------
install -d -m 0755 /etc/apt/keyrings
curl -fsSL https://packages.mozilla.org/apt/repo-signing-key.gpg \
  -o /etc/apt/keyrings/packages.mozilla.org.asc
echo "deb [signed-by=/etc/apt/keyrings/packages.mozilla.org.asc] https://packages.mozilla.org/apt mozilla main" \
  > /etc/apt/sources.list.d/mozilla.list
printf 'Package: *\nPin: origin packages.mozilla.org\nPin-Priority: 1000\n' \
  > /etc/apt/preferences.d/mozilla
apt-get update -y
apt-get install -y firefox
update-alternatives --set x-www-browser /usr/bin/firefox || true

# ------------------------------------------------------------------------------
# New users (AD users, home made at first login) get a Firefox icon and a
# screensaver that waits an hour instead of locking a demo after 5 minutes.
# ------------------------------------------------------------------------------
mkdir -p /etc/skel/Desktop
ln -sf /usr/share/applications/firefox.desktop /etc/skel/Desktop/firefox.desktop

SKEL_XFCONF=/etc/skel/.config/xfce4/xfconf/xfce-perchannel-xml
mkdir -p "$SKEL_XFCONF"
cat > "$SKEL_XFCONF/xfce4-screensaver.xml" <<'XML'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-screensaver" version="1.0">
  <property name="saver" type="empty">
    <property name="idle-activation" type="empty">
      <property name="delay" type="int" value="60"/>
    </property>
  </property>
  <property name="lock" type="empty">
    <property name="enabled" type="bool" value="false"/>
  </property>
</channel>
XML
