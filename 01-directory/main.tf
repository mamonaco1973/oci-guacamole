# ==============================================================================
# Providers and shared values
# ------------------------------------------------------------------------------
# OCI auth comes from ~/.oci/config (DEFAULT profile); apply.sh passes the
# compartment and tenancy OCIDs in as TF_VAR_* values.
# ==============================================================================

terraform {
  required_providers {
    oci = {
      source  = "oracle/oci"
      version = "~> 6.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.0"
    }
    null = {
      source  = "hashicorp/null"
      version = "~> 3.0"
    }
  }
}

provider "oci" {
  region = var.region
}

# Every resource this layer creates carries the lab tag, so destroy.sh can
# search the tenancy for anything left behind. (The mini-AD module's own
# resources are untagged; Terraform state tracks them.)
locals {
  tags = { lab = "oci-guacamole" }
}
