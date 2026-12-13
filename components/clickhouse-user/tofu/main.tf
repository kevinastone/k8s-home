resource "time_rotating" "clickhouse_creds" {
  rotation_days = var.rotation_days
}

resource "random_password" "clickhouse_password" {
  length  = 32
  special = false

  keepers = {
    rotation = time_rotating.clickhouse_creds.id
  }
}

resource "clickhousedbops_user" "user" {
  name                            = var.username
  password_sha256_hash_wo         = sha256(random_password.clickhouse_password.result)
  password_sha256_hash_wo_version = time_rotating.clickhouse_creds.unix
}

resource "clickhousedbops_grant_privilege" "grants" {
  for_each = toset(var.privileges)

  privilege_name    = each.value
  database_name     = var.database
  grantee_user_name = clickhousedbops_user.user.name
  grant_option      = false
}

resource "vault_kv_secret_v2" "clickhouse_creds" {
  mount = "internal"
  name  = "clickhouse/users/${var.username}"

  data_json = jsonencode({
    CLICKHOUSE_USER     = var.username
    CLICKHOUSE_PASSWORD = random_password.clickhouse_password.result
  })

  depends_on = [clickhousedbops_user.user]
}
