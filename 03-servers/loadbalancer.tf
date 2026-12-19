# ==============================================================================
# Flexible load balancer: the only internet-facing piece of the lab
# ------------------------------------------------------------------------------
#   https://<ip>/ (443) ─▶ backend set ─▶ Guacamole :8080
#   http://<ip>/  (80)  ─▶ 301 to https
#
# Notes:
#   - The certificate is self-signed, made by Terraform for the load
#     balancer's IP, so browsers warn once. Its key sits in Terraform state:
#     fine for a lab.
#   - Guacamole carries each desktop over a WebSocket. Guacamole's own
#     keep-alives stop the idle timer firing, but the listeners allow an hour
#     of silence anyway (the default is 60 s).
#   - 10 Mbps is the flexible shape's floor and its cheapest setting; one
#     remote desktop uses a fraction of it.
# ==============================================================================

resource "oci_load_balancer_load_balancer" "guacamole" {
  compartment_id             = local.dir.compartment_ocid
  display_name               = "guacamole-lb"
  shape                      = "flexible"
  is_private                 = false
  subnet_ids                 = [local.dir.public_subnet_ocid]
  network_security_group_ids = [local.dir.nsg_ids["lb"]]
  freeform_tags              = local.tags

  shape_details {
    minimum_bandwidth_in_mbps = 10
    maximum_bandwidth_in_mbps = 10
  }
}

locals {
  lb_ip = oci_load_balancer_load_balancer.guacamole.ip_address_details[0].ip_address
}

# ------------------------------------------------------------------------------
# Backend: the Guacamole server's web app on 8080. It answers 200 at /
# (WEBAPP_CONTEXT: ROOT) once it is up.
# ------------------------------------------------------------------------------
resource "oci_load_balancer_backend_set" "guacamole" {
  name             = "guacamole-backend"
  load_balancer_id = oci_load_balancer_load_balancer.guacamole.id
  policy           = "ROUND_ROBIN"

  health_checker {
    protocol          = "HTTP"
    port              = 8080
    url_path          = "/"
    return_code       = 200
    interval_ms       = 10000
    timeout_in_millis = 5000
    retries           = 3
  }
}

resource "oci_load_balancer_backend" "guacamole" {
  load_balancer_id = oci_load_balancer_load_balancer.guacamole.id
  backendset_name  = oci_load_balancer_backend_set.guacamole.name
  ip_address       = oci_core_instance.guacamole.private_ip
  port             = 8080
}

# ------------------------------------------------------------------------------
# HTTPS (443) with a self-signed certificate
# ------------------------------------------------------------------------------
resource "tls_private_key" "lb" {
  algorithm = "RSA"
  rsa_bits  = 2048
}

resource "tls_self_signed_cert" "lb" {
  private_key_pem       = tls_private_key.lb.private_key_pem
  validity_period_hours = 8760
  ip_addresses          = [local.lb_ip]

  subject {
    common_name  = local.lb_ip
    organization = "Guacamole lab"
  }

  allowed_uses = ["key_encipherment", "digital_signature", "server_auth"]
}

resource "oci_load_balancer_certificate" "guacamole" {
  load_balancer_id   = oci_load_balancer_load_balancer.guacamole.id
  certificate_name   = "guacamole-cert-${substr(sha1(tls_self_signed_cert.lb.cert_pem), 0, 8)}"
  public_certificate = tls_self_signed_cert.lb.cert_pem
  private_key        = tls_private_key.lb.private_key_pem

  # A listener can't lose its certificate: add the new one, switch, delete.
  lifecycle {
    create_before_destroy = true
  }
}

resource "oci_load_balancer_listener" "https" {
  name                     = "guacamole-https"
  load_balancer_id         = oci_load_balancer_load_balancer.guacamole.id
  default_backend_set_name = oci_load_balancer_backend_set.guacamole.name
  port                     = 443
  protocol                 = "HTTP"

  ssl_configuration {
    certificate_name        = oci_load_balancer_certificate.guacamole.certificate_name
    verify_peer_certificate = false
    protocols               = ["TLSv1.2", "TLSv1.3"]
  }

  connection_configuration {
    idle_timeout_in_seconds = 3600
  }
}

# ------------------------------------------------------------------------------
# HTTP (80): every request redirects to the same host and path on HTTPS
# ------------------------------------------------------------------------------
resource "oci_load_balancer_rule_set" "https_redirect" {
  name             = "https_redirect"
  load_balancer_id = oci_load_balancer_load_balancer.guacamole.id

  items {
    action = "REDIRECT"

    conditions {
      attribute_name  = "PATH"
      attribute_value = "/"
      operator        = "FORCE_LONGEST_PREFIX_MATCH"
    }

    redirect_uri {
      protocol = "HTTPS"
      port     = 443
      host     = "{host}"
      path     = "{path}"
      query    = "{query}"
    }

    response_code = 301
  }
}

resource "oci_load_balancer_listener" "http" {
  name                     = "guacamole-http"
  load_balancer_id         = oci_load_balancer_load_balancer.guacamole.id
  default_backend_set_name = oci_load_balancer_backend_set.guacamole.name
  port                     = 80
  protocol                 = "HTTP"
  rule_set_names           = [oci_load_balancer_rule_set.https_redirect.name]
}
