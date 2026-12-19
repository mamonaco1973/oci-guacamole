# ==============================================================================
# Network security groups: who may reach which server
# ------------------------------------------------------------------------------
#   internet ─443/80─▶ Load Balancer ─8080─▶ Guacamole ─3389──────▶ Windows
#                                                      └─22, 3389─▶ Xfce
#
# Design notes:
#   - NSGs attach to each VNIC, like AWS security groups, and a rule can name
#     another NSG as its source. The security lists in network.tf admit
#     nothing, so these rules are the complete list.
#   - The mini-AD module brings its own NSG for the DC's AD ports.
#   - The OCI Bastion (bastion.tf) is the break-glass admin path: SSH to the
#     Linux servers for logs and troubleshooting. Not needed for the demo.
#   - packer-nsg lets Packer SSH into its temporary build VM, which is the
#     only VM that ever gets a public IP; Packer deletes it after the build.
# ==============================================================================

locals {
  nsgs = {
    lb        = "guacamole-lb-nsg"
    guacamole = "guacamole-nsg"
    windows   = "guacamole-windows-nsg"
    xfce      = "guacamole-xfce-nsg"
    packer    = "guacamole-packer-nsg"
  }

  bastion_cidr = "${oci_bastion_bastion.lab.private_endpoint_ip_address}/32"

  # nsg: the NSG the rule belongs to; from: a CIDR, or another NSG's key.
  ingress = {
    lb_https     = { nsg = "lb", port = 443, from = "0.0.0.0/0" }
    lb_http      = { nsg = "lb", port = 80, from = "0.0.0.0/0" }
    guac_lb      = { nsg = "guacamole", port = 8080, from = "lb" }
    guac_bastion = { nsg = "guacamole", port = 22, from = local.bastion_cidr }
    windows_rdp  = { nsg = "windows", port = 3389, from = "guacamole" }
    xfce_rdp     = { nsg = "xfce", port = 3389, from = "guacamole" }
    xfce_ssh     = { nsg = "xfce", port = 22, from = "guacamole" }
    xfce_bastion = { nsg = "xfce", port = 22, from = local.bastion_cidr }
    packer_ssh   = { nsg = "packer", port = 22, from = "0.0.0.0/0" }
  }
}

resource "oci_core_network_security_group" "nsg" {
  for_each       = local.nsgs
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.lab.id
  display_name   = each.value
  freeform_tags  = local.tags
}

resource "oci_core_network_security_group_security_rule" "ingress" {
  for_each                  = local.ingress
  network_security_group_id = oci_core_network_security_group.nsg[each.value.nsg].id
  description               = each.key
  direction                 = "INGRESS"
  protocol                  = "6" # TCP

  # A key of local.nsgs means "from that NSG"; anything else is a CIDR.
  source      = contains(keys(local.nsgs), each.value.from) ? oci_core_network_security_group.nsg[each.value.from].id : each.value.from
  source_type = contains(keys(local.nsgs), each.value.from) ? "NETWORK_SECURITY_GROUP" : "CIDR_BLOCK"

  tcp_options {
    destination_port_range {
      min = each.value.port
      max = each.value.port
    }
  }
}

# Outbound is open from every NSG: NAT for the servers (apt, Docker Hub),
# the backends for the load balancer, the internet for the Packer VM.
resource "oci_core_network_security_group_security_rule" "egress" {
  for_each                  = local.nsgs
  network_security_group_id = oci_core_network_security_group.nsg[each.key].id
  direction                 = "EGRESS"
  protocol                  = "all"
  destination               = "0.0.0.0/0"
  destination_type          = "CIDR_BLOCK"
}
