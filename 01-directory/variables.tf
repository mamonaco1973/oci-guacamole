# ==============================================================================
# Inputs: tenancy, region, and the AD domain's names
# ==============================================================================

variable "compartment_ocid" {
  description = "Compartment for every lab resource (set by apply.sh)"
  type        = string
}

variable "tenancy_ocid" {
  description = "Root tenancy; the mini-AD module's dynamic group lives there"
  type        = string
}

variable "region" {
  description = "OCI region"
  type        = string
  default     = "us-ashburn-1"
}

variable "dns_zone" {
  description = "AD DNS zone / domain (e.g., mcloud.mikecloud.com)"
  type        = string
  default     = "mcloud.mikecloud.com"
}

variable "realm" {
  description = "Kerberos realm (the DNS zone in UPPERCASE)"
  type        = string
  default     = "MCLOUD.MIKECLOUD.COM"
}

variable "netbios" {
  description = "NetBIOS short domain name (e.g., MCLOUD)"
  type        = string
  default     = "MCLOUD"
}

variable "user_base_dn" {
  description = "Container for the demo users"
  type        = string
  default     = "CN=Users,DC=mcloud,DC=mikecloud,DC=com"
}

variable "vcn_name" {
  description = "Display name of the lab's VCN"
  type        = string
  default     = "guacamole-vcn"
}
