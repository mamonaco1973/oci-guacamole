# ==============================================================================
# Outputs: read by 03-servers (terraform_remote_state), apply.sh and
# validate.sh. Passwords are sensitive: terraform output -raw <name>.
# ==============================================================================

output "compartment_ocid" {
  value = var.compartment_ocid
}

output "region" {
  value = var.region
}

output "vcn_id" {
  value = oci_core_vcn.lab.id
}

output "public_subnet_ocid" {
  value = oci_core_subnet.public.id
}

output "private_subnet_ocid" {
  value = oci_core_subnet.private.id
}

output "nsg_ids" {
  description = "NSG OCIDs by role: lb, guacamole, windows, xfce, packer"
  value       = { for k, v in oci_core_network_security_group.nsg : k => v.id }
}

output "bastion_id" {
  value = oci_bastion_bastion.lab.id
}

output "dc_private_ip" {
  value = module.mini_ad.dns_server
}

output "sentinel_bucket" {
  description = "Object Storage bucket the DC writes dc-ready to (module name)"
  value       = "mini-ad-dc-sentinel-${lower(var.netbios)}"
}

output "ssh_public_key" {
  value = tls_private_key.ssh.public_key_openssh
}

output "admin_password" {
  value     = local.admin_password
  sensitive = true
}

output "windows_local_admin_password" {
  value     = local.windows_local_admin_password
  sensitive = true
}

output "jsmith_password" {
  value     = local.passwords["jsmith"]
  sensitive = true
}

output "edavis_password" {
  value     = local.passwords["edavis"]
  sensitive = true
}

output "rpatel_password" {
  value     = local.passwords["rpatel"]
  sensitive = true
}

output "akumar_password" {
  value     = local.passwords["akumar"]
  sensitive = true
}
