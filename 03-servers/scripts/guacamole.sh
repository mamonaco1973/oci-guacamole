#!/bin/bash
# ==============================================================================
# guacamole.sh: Apache Guacamole behind the load balancer (cloud-init, once)
# ------------------------------------------------------------------------------
# Runs guacd, the Guacamole web app and PostgreSQL in Docker on this private
# VM. The load balancer terminates HTTPS and forwards to Tomcat on :8080.
#
#   Sign-in   LDAP against the mini-AD (LDAPS, port 636). Only members of
#             mcloud-users may log in. The DC serves its own CA at
#             http://<dc>/ca.pem; it goes into a Java trust store.
#   Access    Three connections live in PostgreSQL: RDP to the Windows host,
#             and RDP (XRDP, an Xfce desktop) and SSH to the Xfce host. All
#             pass the user's own AD credentials through ($${GUAC_USERNAME} /
#             $${GUAC_PASSWORD} tokens), so one sign-in reaches both. The
#             database grants them to a group named mcloud-users, which
#             Guacamole matches to the AD group.
#   Admin     Members of linux-admins also get Guacamole's ADMINISTER right.
#             The built-in guacadmin account is disabled.
#
# Terraform fills in $${...}-free values (templatefile); the LDAP bind password
# arrives the same way, since the lab has no OCI Vault.
# ==============================================================================
set -euo pipefail
exec > >(tee -a /root/userdata.log | logger -t user-data -s 2>/dev/console) 2>&1
trap 'echo "ERROR at line $LINENO"; exit 1' ERR
echo "guacamole user-data start ($(date -Is))"

export DEBIAN_FRONTEND=noninteractive
GUAC_VERSION="${guac_version}"
GUAC_DIR=/opt/guacamole
mkdir -p "$GUAC_DIR/initdb" "$GUAC_DIR/tls"

# ------------------------------------------------------------------------------
# OCI quirks: IPv4 only, apt-daily racing cloud-init, closed iptables
# ------------------------------------------------------------------------------
# The NAT gateway doesn't route IPv6; with it on, apt and Docker try AAAA
# addresses first and stall.
cat > /etc/sysctl.d/99-disable-ipv6.conf <<'SYSCTL'
net.ipv6.conf.all.disable_ipv6 = 1
net.ipv6.conf.default.disable_ipv6 = 1
SYSCTL
sysctl --system >/dev/null
echo 'Acquire::ForceIPv4 "true";' > /etc/apt/apt.conf.d/99force-ipv4

# apt-daily can grab the dpkg lock before this script runs.
systemctl disable --now apt-daily.timer apt-daily-upgrade.timer \
  unattended-upgrades.service 2>/dev/null || true
pkill -9 -f unattended-upgrade 2>/dev/null || true

# OCI's Ubuntu image rejects all inbound but SSH in iptables. Open the web
# app's port to the VCN (the NSG narrows it to the load balancer).
iptables -I INPUT -p tcp -s 10.0.0.0/24 --dport 8080 -j ACCEPT
netfilter-persistent save || true

# cloud-init can start before DNS and the NAT path work.
until curl -fsS --max-time 10 -o /dev/null http://archive.ubuntu.com/; do
  echo "waiting for outbound internet"
  sleep 15
done

# ------------------------------------------------------------------------------
# Packages: Docker + compose, jq
# ------------------------------------------------------------------------------
for i in $(seq 1 20); do
  apt-get update -y -o APT::Update::Error-Mode=any &&
    apt-get install -y docker.io docker-compose-v2 jq openssl && break
  echo "apt failed ($i/20); retrying"
  pkill -9 -f 'apt|dpkg' 2>/dev/null || true
  sleep 30
done
systemctl enable --now docker

# ------------------------------------------------------------------------------
# Trust the DC's certificate for LDAPS
# ------------------------------------------------------------------------------
# Retry: the DC may still be rebooting after its own setup.
for i in $(seq 1 60); do
  if curl -fsS "http://${dc_fqdn}/ca.pem" -o "$GUAC_DIR/tls/ca.pem" &&
     grep -q "BEGIN CERTIFICATE" "$GUAC_DIR/tls/ca.pem"; then
    break
  fi
  echo "waiting for http://${dc_fqdn}/ca.pem ($i/60)"
  sleep 10
done
grep -q "BEGIN CERTIFICATE" "$GUAC_DIR/tls/ca.pem"

for image in "guacamole/guacamole:$GUAC_VERSION" "guacamole/guacd:$GUAC_VERSION" postgres:16; do
  for i in $(seq 1 10); do
    docker pull -q "$image" && break
    echo "docker pull $image failed ($i/10); retrying"
    sleep 15
  done
done

# keytool from the Guacamole image's own JRE, so the store matches its Java.
docker run --rm --user root --entrypoint keytool -v "$GUAC_DIR/tls:/tls" \
  "guacamole/guacamole:$GUAC_VERSION" \
  -importcert -noprompt -alias mini-ad-ca -file /tls/ca.pem \
  -keystore /tls/truststore.jks -storepass changeit
chmod 644 "$GUAC_DIR/tls/truststore.jks"

# ------------------------------------------------------------------------------
# Database: Guacamole's schema, then this demo's connections and groups
# ------------------------------------------------------------------------------
docker run --rm "guacamole/guacamole:$GUAC_VERSION" \
  /opt/guacamole/bin/initdb.sh --postgresql > "$GUAC_DIR/initdb/001-schema.sql"

# Quoted heredoc: the $${GUAC_...} tokens must reach the database literally;
# Guacamole fills them in with the signed-in user's credentials.
cat > "$GUAC_DIR/initdb/002-demo.sql" <<'SQL'
-- Three connections; each passes the signed-in user's AD credentials through.
INSERT INTO guacamole_connection (connection_name, protocol) VALUES
  ('Windows (RDP)', 'rdp'),
  ('Xfce (RDP)', 'rdp'),
  ('Xfce (SSH)', 'ssh');

INSERT INTO guacamole_connection_parameter (connection_id, parameter_name, parameter_value)
SELECT c.connection_id, p.name, p.value
FROM guacamole_connection c,
     (VALUES ('hostname',    '${windows_ip}'),
             ('port',        '3389'),
             ('username',    '$${GUAC_USERNAME}'),
             ('password',    '$${GUAC_PASSWORD}'),
             ('domain',      '${netbios}'),
             ('security',    'nla'),
             ('ignore-cert', 'true'),
             ('resize-method', 'display-update')) AS p(name, value)
WHERE c.connection_name = 'Windows (RDP)';

-- XRDP does not do NLA: TLS security, and no domain (PAM + SSSD checks the
-- bare username against AD).
INSERT INTO guacamole_connection_parameter (connection_id, parameter_name, parameter_value)
SELECT c.connection_id, p.name, p.value
FROM guacamole_connection c,
     (VALUES ('hostname',    '${xfce_ip}'),
             ('port',        '3389'),
             ('username',    '$${GUAC_USERNAME}'),
             ('password',    '$${GUAC_PASSWORD}'),
             ('security',    'tls'),
             ('ignore-cert', 'true'),
             ('resize-method', 'display-update')) AS p(name, value)
WHERE c.connection_name = 'Xfce (RDP)';

INSERT INTO guacamole_connection_parameter (connection_id, parameter_name, parameter_value)
SELECT c.connection_id, p.name, p.value
FROM guacamole_connection c,
     (VALUES ('hostname', '${xfce_ip}'),
             ('port',     '22'),
             ('username', '$${GUAC_USERNAME}'),
             ('password', '$${GUAC_PASSWORD}')) AS p(name, value)
WHERE c.connection_name = 'Xfce (SSH)';

-- Groups named like the AD groups: Guacamole applies a database group's
-- permissions to LDAP users who are members of the AD group of that name.
INSERT INTO guacamole_entity (name, type) VALUES
  ('mcloud-users', 'USER_GROUP'),
  ('linux-admins', 'USER_GROUP');
INSERT INTO guacamole_user_group (entity_id)
SELECT entity_id FROM guacamole_entity
WHERE type = 'USER_GROUP' AND name IN ('mcloud-users', 'linux-admins');

INSERT INTO guacamole_connection_permission (entity_id, connection_id, permission)
SELECT e.entity_id, c.connection_id, 'READ'
FROM guacamole_entity e, guacamole_connection c
WHERE e.type = 'USER_GROUP' AND e.name = 'mcloud-users';

INSERT INTO guacamole_system_permission (entity_id, permission)
SELECT entity_id, 'ADMINISTER' FROM guacamole_entity
WHERE type = 'USER_GROUP' AND name = 'linux-admins';

-- The built-in guacadmin/guacadmin account is a well-known login: disable it.
UPDATE guacamole_user SET disabled = true
WHERE entity_id = (SELECT entity_id FROM guacamole_entity
                   WHERE type = 'USER' AND name = 'guacadmin');
SQL

# ------------------------------------------------------------------------------
# Compose. Secrets go in .env (root-only); the compose file references them.
# ------------------------------------------------------------------------------
umask 077
cat > "$GUAC_DIR/.env" <<ENV
PG_PASSWORD=$(openssl rand -hex 24)
LDAP_BIND_PASSWORD='${bind_password}'
ENV
umask 022

cat > "$GUAC_DIR/docker-compose.yml" <<'YAML'
services:
  guacd:
    image: guacamole/guacd:${guac_version}
    restart: unless-stopped

  postgres:
    image: postgres:16
    restart: unless-stopped
    environment:
      POSTGRES_DB: guacamole_db
      POSTGRES_USER: guacamole
      POSTGRES_PASSWORD: $${PG_PASSWORD}
    volumes:
      - ./initdb:/docker-entrypoint-initdb.d:ro
      - pgdata:/var/lib/postgresql/data

  guacamole:
    image: guacamole/guacamole:${guac_version}
    restart: unless-stopped
    depends_on: [guacd, postgres]
    ports:
      - "8080:8080"
    volumes:
      - ./tls:/etc/guacamole-tls:ro
    environment:
      GUACD_HOSTNAME: guacd
      # Serve at / instead of /guacamole/, so the load balancer URL is the app.
      WEBAPP_CONTEXT: ROOT
      JAVA_OPTS: "-Djavax.net.ssl.trustStore=/etc/guacamole-tls/truststore.jks -Djavax.net.ssl.trustStorePassword=changeit"

      POSTGRESQL_HOSTNAME: postgres
      POSTGRESQL_DATABASE: guacamole_db
      POSTGRESQL_USERNAME: guacamole
      POSTGRESQL_PASSWORD: $${PG_PASSWORD}
      POSTGRESQL_AUTO_CREATE_ACCOUNTS: "true"

      LDAP_HOSTNAME: ${dc_fqdn}
      LDAP_PORT: "636"
      LDAP_ENCRYPTION_METHOD: ssl
      LDAP_USER_BASE_DN: "CN=Users,${base_dn}"
      LDAP_USERNAME_ATTRIBUTE: sAMAccountName
      LDAP_SEARCH_BIND_DN: "CN=Admin,CN=Users,${base_dn}"
      LDAP_SEARCH_BIND_PASSWORD: $${LDAP_BIND_PASSWORD}
      LDAP_USER_SEARCH_FILTER: "(&(objectClass=user)(memberOf=CN=mcloud-users,CN=Users,${base_dn}))"
      LDAP_GROUP_BASE_DN: "CN=Users,${base_dn}"
      LDAP_GROUP_SEARCH_FILTER: "(objectClass=group)"

volumes:
  pgdata: {}
YAML

cd "$GUAC_DIR"
docker compose up -d

for i in $(seq 1 60); do
  if curl -fsS -o /dev/null http://localhost:8080/; then
    echo "guacamole is answering on :8080"
    break
  fi
  sleep 5
done
echo "guacamole user-data done ($(date -Is))"
