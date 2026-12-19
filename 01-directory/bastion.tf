# ==============================================================================
# OCI Bastion: break-glass SSH to the private Linux servers
# ------------------------------------------------------------------------------
# A managed service (no VM, no charge). A port-forwarding session tunnels SSH
# through it to a server's private IP; README "Troubleshooting" has the
# commands. The NSGs admit SSH only from the bastion's private endpoint.
# ==============================================================================

resource "oci_bastion_bastion" "lab" {
  bastion_type     = "STANDARD"
  compartment_id   = var.compartment_ocid
  target_subnet_id = oci_core_subnet.private.id
  name             = "guacamole-bastion"
  freeform_tags    = local.tags

  # Sessions still need the lab's SSH key; narrow this to your IP if you like.
  client_cidr_block_allow_list = ["0.0.0.0/0"]
}
