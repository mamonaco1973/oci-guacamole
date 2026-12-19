# ==============================================================================
# The Apache Guacamole server: private, behind the load balancer
# ------------------------------------------------------------------------------
# Canonical Ubuntu 24.04 (not the Packer image): it only runs Docker. It
# signs users in against the mini-AD and opens RDP to the Windows host, and
# RDP (XRDP) and SSH to the Xfce host, on their behalf. Setup is in
# scripts/guacamole.sh.
# ==============================================================================

resource "oci_core_instance" "guacamole" {
  availability_domain = local.ad
  compartment_id      = local.dir.compartment_ocid
  display_name        = "guacamole-${local.suffix}"
  shape               = "VM.Standard.E4.Flex"
  freeform_tags       = local.tags

  shape_config {
    ocpus         = 2
    memory_in_gbs = 8 # guacd + Tomcat + PostgreSQL
  }

  source_details {
    source_type = "image"
    source_id   = data.oci_core_images.ubuntu.images[0].id
  }

  # No public IP; the subnet forbids one anyway. The load balancer reaches
  # it on 8080 (guacamole-nsg); outbound goes through the NAT gateway.
  create_vnic_details {
    subnet_id        = local.dir.private_subnet_ocid
    assign_public_ip = false
    hostname_label   = "guacamole-${local.suffix}"
    nsg_ids          = [local.dir.nsg_ids["guacamole"]]
  }

  # A change to the script (or a value in it) replaces the server instead of
  # leaving it running with a stale configuration.
  metadata = {
    ssh_authorized_keys = local.dir.ssh_public_key
    user_data = base64encode(templatefile("${path.module}/scripts/guacamole.sh", {
      guac_version  = var.guac_version
      dc_fqdn       = local.dc_fqdn
      base_dn       = local.base_dn
      netbios       = var.netbios
      bind_password = local.dir.admin_password
      windows_ip    = oci_core_instance.windows.private_ip
      xfce_ip       = oci_core_instance.xfce.private_ip
    }))
  }
}
