#!/bin/bash
# ==============================================================================
# get_password.sh: print a lab account's password
# ------------------------------------------------------------------------------
# The lab keeps no OCI Vault (a deleted vault blocks rebuilds for at least a
# week), so passwords are sensitive Terraform outputs of 01-directory.
#
# Usage: ./get_password.sh <user>
#   user: jsmith, edavis, rpatel, akumar, admin or windows_local_admin
# ==============================================================================
set -euo pipefail
cd "$(dirname "$0")"

user="${1:-}"
case "${user}" in
  jsmith | edavis | rpatel | akumar | admin | windows_local_admin) ;;
  *)
    echo "Usage: $0 <jsmith|edavis|rpatel|akumar|admin|windows_local_admin>" >&2
    exit 1
    ;;
esac

password="$(terraform -chdir=01-directory output -raw "${user}_password" 2>/dev/null)" ||
  { echo "ERROR: No password output for ${user}. Run ./apply.sh first." >&2; exit 1; }
echo "${user}: ${password}"
