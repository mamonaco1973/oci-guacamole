#!/bin/bash
# ==============================================================================
# env.sh: sourced by apply.sh, destroy.sh and validate.sh
# ------------------------------------------------------------------------------
# Compartment: OCI_COMPARTMENT_ID if set, else the tenancy (root). The
# tenancy is always needed: the mini-AD module's dynamic group lives there.
# ==============================================================================
TENANCY_OCID=$(awk -F'=' '/^tenancy[[:space:]]*=/ {gsub(/[[:space:]]/, "", $2); print $2; exit}' ~/.oci/config)
OCI_COMPARTMENT_ID="${OCI_COMPARTMENT_ID:-$TENANCY_OCID}"
export TF_VAR_tenancy_ocid="$TENANCY_OCID"
export TF_VAR_compartment_ocid="$OCI_COMPARTMENT_ID"

# Packer's image name; apply.sh builds it, destroy.sh deletes every copy.
IMAGE_NAME="guacamole-xfce-image"

# OCIDs of every AVAILABLE image with that name, newest first.
xfce_images() {
  oci compute image list --compartment-id "$OCI_COMPARTMENT_ID" --all \
    --display-name "$IMAGE_NAME" --lifecycle-state AVAILABLE \
    --sort-by TIMECREATED --sort-order DESC \
    --query 'data[].id' --raw-output 2>/dev/null | jq -r '.[]?'
}
