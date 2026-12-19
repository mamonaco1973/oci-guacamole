#!/bin/bash
# ==============================================================================
# check_env.sh: tools in PATH and a working OCI CLI login
# ------------------------------------------------------------------------------
# OCI auth is the CLI's own: ~/.oci/config, DEFAULT profile. Terraform's OCI
# provider and Packer's oracle plugin read the same file.
# ==============================================================================
set -euo pipefail

echo "NOTE: Validating that required commands are available in PATH."
missing=0
for cmd in oci terraform packer jq curl; do
  if command -v "$cmd" >/dev/null 2>&1; then
    echo "NOTE: $cmd is found in the current PATH."
  else
    echo "ERROR: $cmd is not found in the current PATH."
    missing=1
  fi
done
[ "$missing" -eq 0 ] || { echo "ERROR: One or more required commands are missing."; exit 1; }
echo "NOTE: All required commands are available."

echo "NOTE: Checking the OCI CLI login (~/.oci/config)."
if ! oci os ns get >/dev/null 2>&1; then
  echo "ERROR: The OCI CLI can't authenticate. Check ~/.oci/config."
  exit 1
fi
if [ -z "${OCI_COMPARTMENT_ID:-}" ]; then
  echo "NOTE: OCI_COMPARTMENT_ID is not set; using the tenancy (root compartment)."
fi
echo "NOTE: OCI CLI authentication successful."
