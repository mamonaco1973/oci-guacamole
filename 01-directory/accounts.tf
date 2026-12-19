# ==============================================================================
# Credentials: SSH key, admin passwords, demo-user passwords
# ------------------------------------------------------------------------------
# No OCI Vault: a deleted vault sits in PENDING_DELETION for at least 7 days
# and still counts against the tenancy's vault limit, which breaks
# destroy/rebuild. Passwords live in Terraform state as sensitive outputs and
# reach the servers through templatefile() in their user data.
# ==============================================================================

# RSA, not ECDSA: OCI Bastion sessions accept only RSA keys.
resource "tls_private_key" "ssh" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

resource "local_file" "private_key" {
  content         = tls_private_key.ssh.private_key_openssh
  filename        = "${path.module}/keys/Private_Key"
  file_permission = "0600"
}

resource "local_file" "public_key" {
  content         = tls_private_key.ssh.public_key_openssh
  filename        = "${path.module}/keys/Private_Key.pub"
  file_permission = "0644"
}

# ------------------------------------------------------------------------------
# Admin and Windows local-admin passwords: long and random. The "A" prefix
# guarantees the uppercase letter AD's complexity rule wants.
# ------------------------------------------------------------------------------
resource "random_password" "admin" {
  length           = 24
  special          = true
  override_special = "_-."
}

resource "random_password" "windows_local_admin" {
  length           = 24
  special          = true
  override_special = "_-."
}

# ------------------------------------------------------------------------------
# Demo users: <word>-<6 digits>, easy to type in a video, still meets AD's
# complexity rule (lowercase, digit, symbol).
# ------------------------------------------------------------------------------
locals {
  memorable_words = [
    "bright", "simple", "orange", "window", "little",
    "people", "friend", "yellow", "animal", "family",
    "circle", "moment", "summer", "button", "planet",
    "rocket", "silver", "forest", "stream", "butter",
    "castle", "wonder", "gentle", "driver", "coffee",
  ]

  ad_users = {
    jsmith = "John Smith"
    edavis = "Emily Davis"
    rpatel = "Raj Patel"
    akumar = "Amit Kumar"
  }
}

resource "random_shuffle" "word" {
  for_each     = local.ad_users
  input        = local.memorable_words
  result_count = 1
}

resource "random_integer" "num" {
  for_each = local.ad_users
  min      = 100000
  max      = 999999
}

locals {
  admin_password               = "A${random_password.admin.result}"
  windows_local_admin_password = "A${random_password.windows_local_admin.result}"

  passwords = {
    for user in keys(local.ad_users) :
    user => "${random_shuffle.word[user].result[0]}-${random_integer.num[user].result}"
  }
}
