# ==============================================================================
# The Xfce desktop host: the Packer image (02-packer), private
# ------------------------------------------------------------------------------
# scripts/xfce.sh joins it to the mini-AD with SSSD at first boot, so AD
# users sign in with their own password and get a home directory on first
# login. Guacamole reaches it on 3389 (XRDP) and 22 (xfce-nsg).
# ==============================================================================

resource "oci_core_instance" "xfce" {
  availability_domain = local.ad
  compartment_id      = local.dir.compartment_ocid
  display_name        = "xfce-${local.suffix}"
  shape               = "VM.Standard.E4.Flex"
  freeform_tags       = local.tags

  shape_config {
    ocpus         = 2
    memory_in_gbs = 8 # a desktop session per user
  }

  source_details {
    source_type = "image"
    source_id   = var.xfce_image_ocid
  }

  create_vnic_details {
    subnet_id        = local.dir.private_subnet_ocid
    assign_public_ip = false
    hostname_label   = "xfce-${local.suffix}"
    nsg_ids          = [local.dir.nsg_ids["xfce"]]
  }

  metadata = {
    ssh_authorized_keys = local.dir.ssh_public_key
    user_data = base64encode(templatefile("${path.module}/scripts/xfce.sh", {
      domain_fqdn    = var.dns_zone
      realm          = var.realm
      admin_password = local.dir.admin_password
    }))
  }
}
