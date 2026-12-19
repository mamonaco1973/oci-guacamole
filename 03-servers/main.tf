# ==============================================================================
# Providers, the directory layer's outputs, and shared values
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
  }
}

data "terraform_remote_state" "directory" {
  backend = "local"
  config = {
    path = "${path.module}/../01-directory/terraform.tfstate"
  }
}

provider "oci" {
  region = local.dir.region
}

locals {
  dir  = data.terraform_remote_state.directory.outputs
  tags = { lab = "oci-guacamole" }

  # The directory's root, from dns_zone (DC=mcloud,DC=mikecloud,DC=com).
  base_dn = join(",", [for part in split(".", var.dns_zone) : "DC=${part}"])

  # Guacamole's LDAPS target and where it fetches the DC's CA
  # (http://<dc>/ca.pem). A name, not an IP: it is the name in the DC's
  # certificate. Resolves through the DC, which DHCP hands out as DNS.
  dc_fqdn = "ad1.${var.dns_zone}"

  # Fresh computer names each build: a rebuilt host never collides with a
  # computer account left in AD. Under 15 characters for NetBIOS.
  suffix = random_id.suffix.hex
}

resource "random_id" "suffix" {
  byte_length = 2
}

data "oci_identity_availability_domains" "ads" {
  compartment_id = local.dir.compartment_ocid
}

locals {
  ad = data.oci_identity_availability_domains.ads.availability_domains[0].name
}

# ------------------------------------------------------------------------------
# Images: Canonical Ubuntu 24.04 for Guacamole, Windows Server 2022, and the
# Packer-built Xfce image (apply.sh passes its OCID in)
# ------------------------------------------------------------------------------
data "oci_core_images" "ubuntu" {
  compartment_id           = local.dir.compartment_ocid
  operating_system         = "Canonical Ubuntu"
  operating_system_version = "24.04"
  shape                    = "VM.Standard.E4.Flex"
  sort_by                  = "TIMECREATED"
  sort_order               = "DESC"
}

data "oci_core_images" "windows" {
  compartment_id           = local.dir.compartment_ocid
  operating_system         = "Windows"
  operating_system_version = "Server 2022 Standard"
  shape                    = "VM.Standard.E4.Flex"
  sort_by                  = "TIMECREATED"
  sort_order               = "DESC"
}
