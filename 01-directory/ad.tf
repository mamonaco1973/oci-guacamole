# ==============================================================================
# mini-AD: a Samba 4 domain controller on an Ampere A1 VM
# ------------------------------------------------------------------------------
# module-oci-mini-ad builds the DC in the private subnet, seeds the users and
# groups from users.json, and waits for the DC to write a "dc-ready" object
# to an Object Storage bucket (the sentinel) before it points the VCN's DHCP
# DNS at the DC. So when this layer finishes, the domain is up.
# ==============================================================================

module "mini_ad" {
  source = "github.com/mamonaco1973/module-oci-mini-ad"

  compartment_id = var.compartment_ocid
  tenancy_ocid   = var.tenancy_ocid

  netbios      = var.netbios
  realm        = var.realm
  dns_zone     = var.dns_zone
  user_base_dn = var.user_base_dn
  users_json   = local.users_json

  ad_admin_password = local.admin_password

  vcn_id                      = oci_core_vcn.lab.id
  vcn_default_dhcp_options_id = oci_core_vcn.lab.default_dhcp_options_id
  subnet_ocid                 = oci_core_subnet.private.id
  ssh_public_key              = tls_private_key.ssh.public_key_openssh

  # The DC's bootstrap installs packages, so outbound must work first.
  depends_on = [
    oci_core_nat_gateway.nat,
    oci_core_route_table.private,
  ]
}

locals {
  users_json = templatefile("${path.module}/scripts/users.json.template", {
    USER_BASE_DN    = var.user_base_dn
    DNS_ZONE        = var.dns_zone
    REALM           = var.realm
    NETBIOS         = var.netbios
    jsmith_password = local.passwords["jsmith"]
    edavis_password = local.passwords["edavis"]
    rpatel_password = local.passwords["rpatel"]
    akumar_password = local.passwords["akumar"]
  })
}
