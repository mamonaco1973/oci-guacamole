# ==============================================================================
# Inputs (the domain names must match 01-directory)
# ==============================================================================

variable "xfce_image_ocid" {
  description = "Packer-built Xfce image (apply.sh looks it up by name)"
  type        = string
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

variable "guac_version" {
  description = "Apache Guacamole release (Docker image tag)"
  type        = string
  default     = "1.6.0"
}
