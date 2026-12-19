#!/bin/bash
# ==============================================================================
# apply.sh - Guacamole + Active Directory on OCI: build
# ------------------------------------------------------------------------------
# Three phases:
#   1. 01-directory: VCN, NAT gateway, NSGs, bastion, credentials, mini-AD.
#   2. 02-packer:    the Xfce + XRDP image (skipped when one exists; set
#                    REBUILD_IMAGE=1 to build a fresh one).
#   3. 03-servers:   the load balancer, Guacamole, and the Windows and Xfce
#                    servers.
# Then validate.sh checks the result.
#
# Re-running is safe: Terraform converges each layer to its configuration.
# ==============================================================================
set -euo pipefail
cd "$(dirname "$0")"
START=${SECONDS}

./check_env.sh
source ./env.sh

# ------------------------------------------------------------------------------
# Phase 1: directory layer (network, NSGs, credentials, mini-AD)
# ------------------------------------------------------------------------------
echo "NOTE: Building the network, credentials and mini-AD..."
cd 01-directory
terraform init -input=false
terraform apply -auto-approve
cd ..

# ------------------------------------------------------------------------------
# Phase 2: Xfce image (Packer's build VM runs in the public subnet)
# ------------------------------------------------------------------------------
IMAGE_OCID=$(xfce_images | head -n 1)
if [ -n "${IMAGE_OCID}" ] && [ -z "${REBUILD_IMAGE:-}" ]; then
  echo "NOTE: Reusing image ${IMAGE_NAME}; set REBUILD_IMAGE=1 to rebuild."
else
  dir_out() { terraform -chdir=01-directory output -raw "$1"; }
  AD=$(oci iam availability-domain list --compartment-id "$OCI_COMPARTMENT_ID" \
    --query 'data[0].name' --raw-output)
  BASE_IMAGE=$(oci compute image list --compartment-id "$OCI_COMPARTMENT_ID" \
    --operating-system "Canonical Ubuntu" --operating-system-version "24.04" \
    --shape "VM.Standard.E4.Flex" --lifecycle-state AVAILABLE \
    --sort-by TIMECREATED --sort-order DESC \
    --query 'data[0].id' --raw-output)
  SUBNET=$(dir_out public_subnet_ocid)
  PACKER_NSG=$(terraform -chdir=01-directory output -json nsg_ids | jq -r .packer)

  echo "NOTE: Building the Xfce + XRDP image with Packer..."
  cd 02-packer
  packer init .
  packer build \
    -var "compartment_ocid=${OCI_COMPARTMENT_ID}" \
    -var "availability_domain=${AD}" \
    -var "base_image_ocid=${BASE_IMAGE}" \
    -var "subnet_ocid=${SUBNET}" \
    -var "nsg_ocid=${PACKER_NSG}" \
    xfce.pkr.hcl
  cd ..
  IMAGE_OCID=$(xfce_images | head -n 1)
fi
[ -n "${IMAGE_OCID}" ] || { echo "ERROR: No ${IMAGE_NAME} image found."; exit 1; }
echo "NOTE: Using image ${IMAGE_NAME}: ${IMAGE_OCID}"

# ------------------------------------------------------------------------------
# Phase 3: load balancer, Guacamole and the servers
# ------------------------------------------------------------------------------
echo "NOTE: Building the load balancer, Guacamole and servers..."
cd 03-servers
terraform init -input=false
terraform apply -var="xfce_image_ocid=${IMAGE_OCID}" -auto-approve
cd ..

# ------------------------------------------------------------------------------
# Build validation
# ------------------------------------------------------------------------------
echo "NOTE: Running build validation..."
./validate.sh

ELAPSED=$((SECONDS - START))
printf 'NOTE: Infrastructure build complete in %dm%02ds.\n' $((ELAPSED / 60)) $((ELAPSED % 60))
