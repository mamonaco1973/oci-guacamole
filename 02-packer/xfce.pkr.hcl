# ==============================================================================
# Packer: the Xfce desktop image (Ubuntu 24.04 + Xfce + XRDP + Firefox)
# ------------------------------------------------------------------------------
# A lean desktop: the Xubuntu minimal session, XRDP, Firefox, and the
# SSSD/realmd packages for the domain join. The join itself happens at boot
# (03-servers), since a computer account can't be baked into a shared image.
#
# Notes:
#   - apply.sh passes the compartment, availability domain, base image,
#     public subnet and packer NSG in.
#   - The temporary build VM is the only VM with a public IP: Packer SSHes in
#     over it (packer-nsg admits 22) and deletes the VM when the build ends.
#   - The image and the build VM carry the lab tag; destroy.sh deletes every
#     image with this name.
# ==============================================================================

packer {
  required_plugins {
    oracle = {
      source  = "github.com/hashicorp/oracle"
      version = "~> 1"
    }
  }
}

variable "compartment_ocid" {
  type = string
}

variable "availability_domain" {
  type = string
}

variable "base_image_ocid" {
  type = string
}

variable "subnet_ocid" {
  type = string
}

variable "nsg_ocid" {
  type = string
}

source "oracle-oci" "xfce" {
  compartment_ocid    = var.compartment_ocid
  availability_domain = var.availability_domain
  base_image_ocid     = var.base_image_ocid
  image_name          = "guacamole-xfce-image"
  shape               = "VM.Standard.E4.Flex"

  # 4 OCPUs: the desktop install is apt-bound, so cores mostly help unpack.
  shape_config {
    ocpus         = 4
    memory_in_gbs = 16
  }

  create_vnic_details {
    subnet_id        = var.subnet_ocid
    assign_public_ip = true
    nsg_ids          = [var.nsg_ocid]
  }

  ssh_username = "ubuntu"

  tags          = { lab = "oci-guacamole" }
  instance_tags = { lab = "oci-guacamole" }
}

build {
  sources = ["source.oracle-oci.xfce"]

  provisioner "shell" {
    scripts = [
      "./scripts/01-packages.sh",
      "./scripts/02-desktop.sh",
      "./scripts/03-xrdp.sh",
    ]
    execute_command = "sudo -E bash '{{.Path}}'"
  }
}
