# ==============================================================================
# Windows Server 2022: private, joined to the mini-AD at first boot
# ------------------------------------------------------------------------------
# cloudbase-init runs scripts/windows.ps1 once: domain join, RDP rights for
# mcloud-users, then a reboot. Users reach it only through Guacamole (RDP
# from guacamole-nsg), signed in as MCLOUD\<user>.
# ==============================================================================

resource "oci_core_instance" "windows" {
  availability_domain = local.ad
  compartment_id      = local.dir.compartment_ocid
  display_name        = "win-${local.suffix}"
  shape               = "VM.Standard.E4.Flex"
  freeform_tags       = local.tags

  shape_config {
    ocpus         = 2
    memory_in_gbs = 8
  }

  source_details {
    source_type = "image"
    source_id   = data.oci_core_images.windows.images[0].id
  }

  create_vnic_details {
    subnet_id        = local.dir.private_subnet_ocid
    assign_public_ip = false
    hostname_label   = "win-${local.suffix}"
    nsg_ids          = [local.dir.nsg_ids["windows"]]
  }

  metadata = {
    user_data = base64encode(templatefile("${path.module}/scripts/windows.ps1", {
      domain_fqdn                  = var.dns_zone
      netbios                      = var.netbios
      admin_password               = local.dir.admin_password
      windows_local_admin_password = local.dir.windows_local_admin_password
    }))
  }
}
