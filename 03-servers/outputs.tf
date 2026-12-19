# ==============================================================================
# Outputs (read by validate.sh)
# ==============================================================================

output "guacamole_url" {
  description = "Guacamole sign-in page (self-signed certificate)"
  value       = "https://${local.lb_ip}/"
}

output "lb_id" {
  value = oci_load_balancer_load_balancer.guacamole.id
}

output "backend_set_name" {
  value = oci_load_balancer_backend_set.guacamole.name
}

output "guacamole_private_ip" {
  value = oci_core_instance.guacamole.private_ip
}

output "windows_private_ip" {
  value = oci_core_instance.windows.private_ip
}

output "xfce_private_ip" {
  value = oci_core_instance.xfce.private_ip
}
