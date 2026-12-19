#!/bin/bash
# ==============================================================================
# validate.sh - Guacamole + Active Directory on OCI: deployment check
# ------------------------------------------------------------------------------
# One numbered line per check, then a summary:
#   1. The mini-AD wrote its dc-ready sentinel to Object Storage.
#   2. The load balancer reports Guacamole healthy (its setup runs a few
#      minutes after Terraform finishes, so this waits).
#   3. HTTPS answers 200 (self-signed certificate, so curl -k).
#   4. HTTP redirects to HTTPS.
#   5. jsmith signs in to Guacamole's API: LDAPS to AD, mcloud-users gate.
#   6. jsmith sees the three connections, granted through mcloud-users.
#   7. The built-in guacadmin/guacadmin login is refused.
#   8. No server in the lab's subnets has a public IP.
# ==============================================================================
set -euo pipefail
cd "$(dirname "$0")"
source ./env.sh

TOTAL=8
N=0
fail() { echo "FAIL"; echo "ERROR: $*" >&2; exit 1; }
step() { N=$((N + 1)); printf '%2d. %-60s' "${N}" "$1"; }
pass() { echo "PASS${1:+  $1}"; }

dir_out() { terraform -chdir=01-directory output -raw "$1" 2>/dev/null || true; }
srv_out() { terraform -chdir=03-servers output -raw "$1" 2>/dev/null || true; }

URL="$(srv_out guacamole_url)"
[ -n "${URL}" ] || { echo "ERROR: No guacamole_url output. Run ./apply.sh first."; exit 1; }
LB_ID="$(srv_out lb_id)"
BACKEND_SET="$(srv_out backend_set_name)"
NS="$(oci os ns get --query data --raw-output)"

# ------------------------------------------------------------------------------
# The domain controller
# ------------------------------------------------------------------------------
step "mini-AD sentinel dc-ready in Object Storage"
oci os object head --namespace-name "${NS}" \
  --bucket-name "$(dir_out sentinel_bucket)" --name dc-ready >/dev/null 2>&1 ||
  fail "No dc-ready object: the DC's bootstrap did not finish."
pass

# ------------------------------------------------------------------------------
# The load balancer and Guacamole behind it
# ------------------------------------------------------------------------------
step "Load balancer reports Guacamole healthy"
STATUS=""
for ((i = 0; i < 90; i++)); do
  STATUS="$(oci lb backend-set-health get --load-balancer-id "${LB_ID}" \
    --backend-set-name "${BACKEND_SET}" --query data.status --raw-output 2>/dev/null || true)"
  [ "${STATUS}" = "OK" ] && break
  sleep 10
done
[ "${STATUS}" = "OK" ] || fail "Backend set is '${STATUS}' after 15 minutes. See README, Troubleshooting."
pass

step "HTTPS answers 200 at the load balancer"
CODE=""
for ((i = 0; i < 20; i++)); do
  CODE="$(curl -sk --max-time 15 -o /dev/null -w '%{http_code}' "${URL}" || true)"
  [ "${CODE}" = "200" ] && break
  sleep 10
done
[ "${CODE}" = "200" ] || fail "${URL} answered ${CODE}."
pass

step "HTTP redirects to HTTPS"
REDIRECT="$(curl -s --max-time 15 -o /dev/null -w '%{http_code} %{redirect_url}' "${URL/https:/http:}" || true)"
# The load balancer may spell out the default port (https://<ip>:443/).
REDIRECT="${REDIRECT/:443\//\/}"
[ "${REDIRECT}" = "301 ${URL}" ] || fail "http:// answered '${REDIRECT}'."
pass

# ------------------------------------------------------------------------------
# Sign in as an AD user and list the connections Guacamole grants
# ------------------------------------------------------------------------------
JSMITH="$(dir_out jsmith_password)"
token_for() {
  curl -sk --max-time 15 -X POST "${URL}api/tokens" \
    --data-urlencode "username=$1" --data-urlencode "password=$2" |
    jq -r '.authToken // empty' 2>/dev/null || true
}

step "Sign-in as jsmith (LDAPS to AD)"
TOKEN=""
for ((i = 0; i < 12; i++)); do
  TOKEN="$(token_for jsmith "${JSMITH}")"
  [ -n "${TOKEN}" ] && break
  sleep 10
done
[ -n "${TOKEN}" ] || fail "jsmith could not sign in. See README, Troubleshooting."
pass

step "jsmith sees the three connections"
EXPECTED="Windows (RDP), Xfce (RDP), Xfce (SSH)"
CONNECTIONS=""
# Retried: right after a user's first LDAPS sign-in the API can answer with
# something other than the connection list.
for ((i = 0; i < 12; i++)); do
  CONNECTIONS="$(curl -sk --max-time 15 "${URL}api/session/data/postgresql/connections" \
    -H "Guacamole-Token: ${TOKEN}" |
    jq -r '[.[].name] | sort | join(", ")' 2>/dev/null || true)"
  [ "${CONNECTIONS}" = "${EXPECTED}" ] && break
  sleep 10
done
[ "${CONNECTIONS}" = "${EXPECTED}" ] || fail "Expected '${EXPECTED}', got '${CONNECTIONS}'."
pass
curl -sk -o /dev/null -X DELETE "${URL}api/session" -H "Guacamole-Token: ${TOKEN}" || true

step "Built-in guacadmin/guacadmin login refused"
[ -z "$(token_for guacadmin guacadmin)" ] || fail "guacadmin signed in."
pass

# ------------------------------------------------------------------------------
# Only the load balancer (and the NAT gateway, outbound only) is public
# ------------------------------------------------------------------------------
step "No server has a public IP"
VNICS=""
for subnet in "$(dir_out private_subnet_ocid)" "$(dir_out public_subnet_ocid)"; do
  VNICS+="$(oci network private-ip list --subnet-id "${subnet}" --all \
    --raw-output 2>/dev/null | jq -r '.data[]? | ."vnic-id" // empty') "
done
# The load balancer's VNIC in the public subnet holds its own public IP:
# that one is expected. Anything else public is a server.
LB_IP="${URL#https://}"
LB_IP="${LB_IP%/}"
COUNT=0
PUBLIC=""
for vnic in $(echo "${VNICS}" | tr ' ' '\n' | sort -u); do
  ip="$(oci network vnic get --vnic-id "${vnic}" --query 'data."public-ip"' --raw-output 2>/dev/null || true)"
  [ "${ip}" = "${LB_IP}" ] && continue
  COUNT=$((COUNT + 1))
  [ -n "${ip}" ] && [ "${ip}" != "null" ] && PUBLIC+="${ip} "
done
[ "${COUNT}" -ge 4 ] || fail "Found ${COUNT} server VNICs; expected 4 (DC, Guacamole, Windows, Xfce)."
[ -z "${PUBLIC}" ] || fail "Public IPs found: ${PUBLIC}"
pass "(${COUNT} VNICs)"

# ------------------------------------------------------------------------------
# Summary
# ------------------------------------------------------------------------------
cat <<SUMMARY

Guacamole + Active Directory on OCI
===================================
URL      : ${URL}
           Self-signed certificate: the browser warns once;
           choose Advanced > Proceed.
Sign in  : jsmith / ${JSMITH}
           (any mcloud-users member; other passwords:
           ./get_password.sh <user>)
Connect  : Windows (RDP), Xfce (RDP desktop) and Xfce (SSH),
           as the signed-in user.
SUMMARY

[ "${N}" -eq "${TOTAL}" ] || echo "WARNING: ran ${N} checks, expected ${TOTAL}."
echo
echo "All ${N} checks passed."
