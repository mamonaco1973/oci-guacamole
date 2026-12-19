#!/bin/bash
# ==============================================================================
# destroy.sh - Guacamole + Active Directory on OCI: teardown
# ------------------------------------------------------------------------------
#   1. 03-servers: load balancer, Guacamole, Windows and Xfce servers.
#   2. Every guacamole-xfce-image (Packer creates them outside Terraform).
#   3. 01-directory: mini-AD, bastion, NSGs, network, credentials.
#   4. A tenancy search for anything still tagged lab=oci-guacamole.
#
# Notes:
#   - Idempotent: a phase with nothing left is skipped, so a re-run after a
#     partial failure picks up where it stopped.
#   - This permanently deletes everything the lab created.
# ==============================================================================
set -euo pipefail
cd "$(dirname "$0")"

./check_env.sh
source ./env.sh

# Resources a Terraform directory still tracks (0 when none or no state).
# A failed init stops the script: counting it as 0 would skip a phase that
# still has resources.
tracked() {
  (cd "$1" && terraform init -input=false >/dev/null) ||
    { echo "ERROR: terraform init failed in $1; re-run ./destroy.sh." >&2; return 1; }
  (cd "$1" && terraform state list 2>/dev/null | wc -l)
}

# ------------------------------------------------------------------------------
# Phase 1: the server layer. Its image variable is only a source_id, so a
# placeholder is fine once the image may already be gone.
# ------------------------------------------------------------------------------
# Assigned first: set -e ignores a failure inside "[ $(...) ]", not here.
count=$(tracked 03-servers)
if [ "${count}" -gt 0 ]; then
  echo "NOTE: Destroying the load balancer, Guacamole and servers..."
  terraform -chdir=03-servers destroy -auto-approve \
    -var="xfce_image_ocid=ocid1.image.placeholder"
else
  echo "NOTE: 03-servers has nothing to destroy; skipping."
fi

# ------------------------------------------------------------------------------
# Phase 2: every Packer image of this lab
# ------------------------------------------------------------------------------
for image in $(xfce_images); do
  echo "NOTE: Deleting image ${IMAGE_NAME}: ${image}"
  oci compute image delete --image-id "${image}" --force
done

# ------------------------------------------------------------------------------
# Phase 3: the directory layer
# ------------------------------------------------------------------------------
count=$(tracked 01-directory)
if [ "${count}" -gt 0 ]; then
  echo "NOTE: Destroying the mini-AD, bastion and network..."
  terraform -chdir=01-directory destroy -auto-approve
else
  echo "NOTE: 01-directory has nothing to destroy; skipping."
fi
rm -f 01-directory/keys/Private_Key 01-directory/keys/Private_Key.pub

# ------------------------------------------------------------------------------
# Phase 4: leftovers. OCI's search index trails deletions by a minute or
# two, so wait until everything tagged is in a terminal state.
# ------------------------------------------------------------------------------
echo "NOTE: Checking the tenancy for resources still tagged lab=oci-guacamole..."
query="query all resources where (freeformTags.key = 'lab' && freeformTags.value = 'oci-guacamole') && lifeCycleState != 'TERMINATED' && lifeCycleState != 'DELETED'"
left=""
for ((i = 0; i < 20; i++)); do
  left=$(oci search resource structured-search --query-text "${query}" \
    --raw-output 2>/dev/null |
    jq -r '.data.items[]? | "\(."resource-type")  \(."display-name")  \(."lifecycle-state")"')
  [ -z "${left}" ] && break
  sleep 15
done
if [ -n "${left}" ]; then
  echo "WARNING: Still present (check the OCI console):"
  echo "${left}"
  exit 1
fi
echo "NOTE: Nothing tagged lab=oci-guacamole is left."
echo "NOTE: Guacamole lab resources have been destroyed."
