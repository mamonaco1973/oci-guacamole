# ==============================================================================
# Network: one VCN, a public subnet for the load balancer, a private subnet
# for every server
# ------------------------------------------------------------------------------
#   public-subnet  10.0.0.64/26  load balancer (and the temporary Packer VM)
#   private-subnet 10.0.0.0/26   DC, Guacamole, Windows, Xfce: no public IPs
#
# Design notes:
#   - The private subnet routes 0.0.0.0/0 to a NAT gateway: outbound only.
#   - Neither security list admits anything but ICMP path-MTU messages. Who
#     may reach which server is decided per VNIC by the NSGs in firewall.tf,
#     so the security lists can't quietly widen those rules (OCI allows
#     traffic that either one permits).
#   - The mini-AD module points the VCN's default DHCP options at the DC
#     once it is up, so every server resolves the AD domain.
# ==============================================================================

resource "oci_core_vcn" "lab" {
  compartment_id = var.compartment_ocid
  cidr_block     = "10.0.0.0/24"
  display_name   = var.vcn_name
  dns_label      = "guacvcn" # alphanumeric, <= 15 chars
  freeform_tags  = local.tags
}

resource "oci_core_internet_gateway" "igw" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.lab.id
  display_name   = "guacamole-igw"
  enabled        = true
  freeform_tags  = local.tags
}

resource "oci_core_nat_gateway" "nat" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.lab.id
  display_name   = "guacamole-nat"
  freeform_tags  = local.tags
}

# ------------------------------------------------------------------------------
# Route tables
# ------------------------------------------------------------------------------
resource "oci_core_route_table" "public" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.lab.id
  display_name   = "guacamole-public-rt"
  freeform_tags  = local.tags

  route_rules {
    destination       = "0.0.0.0/0"
    destination_type  = "CIDR_BLOCK"
    network_entity_id = oci_core_internet_gateway.igw.id
  }
}

resource "oci_core_route_table" "private" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.lab.id
  display_name   = "guacamole-private-rt"
  freeform_tags  = local.tags

  route_rules {
    destination       = "0.0.0.0/0"
    destination_type  = "CIDR_BLOCK"
    network_entity_id = oci_core_nat_gateway.nat.id
  }
}

# ------------------------------------------------------------------------------
# Security lists: egress plus path-MTU discovery only (see firewall.tf)
# ------------------------------------------------------------------------------
resource "oci_core_security_list" "lab" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.lab.id
  display_name   = "guacamole-sl"
  freeform_tags  = local.tags

  # ICMP 3/4 ("fragmentation needed"): without it large TLS records can
  # stall on paths with a smaller MTU.
  ingress_security_rules {
    protocol = "1"
    source   = "0.0.0.0/0"
    icmp_options {
      type = 3
      code = 4
    }
  }

  egress_security_rules {
    protocol    = "all"
    destination = "0.0.0.0/0"
  }
}

# ------------------------------------------------------------------------------
# Subnets
# ------------------------------------------------------------------------------
resource "oci_core_subnet" "public" {
  compartment_id    = var.compartment_ocid
  vcn_id            = oci_core_vcn.lab.id
  cidr_block        = "10.0.0.64/26"
  display_name      = "public-subnet"
  dns_label         = "public"
  route_table_id    = oci_core_route_table.public.id
  security_list_ids = [oci_core_security_list.lab.id]
  freeform_tags     = local.tags
}

resource "oci_core_subnet" "private" {
  compartment_id             = var.compartment_ocid
  vcn_id                     = oci_core_vcn.lab.id
  cidr_block                 = "10.0.0.0/26"
  display_name               = "private-subnet"
  dns_label                  = "private"
  prohibit_public_ip_on_vnic = true # enforced by OCI, not just by habit
  route_table_id             = oci_core_route_table.private.id
  security_list_ids          = [oci_core_security_list.lab.id]
  freeform_tags              = local.tags
}
