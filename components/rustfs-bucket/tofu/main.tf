locals {
  bucket_name = coalesce(var.bucket_name, var.AWS_ACCESS_KEY_ID)
  secret_key  = var.use_openbao ? random_password.s3_secret_key[0].result : var.AWS_SECRET_ACCESS_KEY
}

resource "time_rotating" "s3_creds" {
  count         = var.use_openbao ? 1 : 0
  rotation_days = var.rotation_days
}

resource "random_password" "s3_secret_key" {
  count   = var.use_openbao ? 1 : 0
  length  = 32
  special = false

  keepers = {
    rotation = time_rotating.s3_creds[0].id
  }
}

resource "rustfs_bucket" "bucket" {
  name          = local.bucket_name
  force_destroy = var.force_destroy
}

resource "rustfs_policy" "policy" {
  name = local.bucket_name
  statement = [
    {
      action = ["s3:*"]
      effect = "Allow"
      resource = [
        "arn:aws:s3:::${local.bucket_name}",
        "arn:aws:s3:::${local.bucket_name}/*"
      ]
    }
  ]
}

resource "rustfs_user" "user" {
  access_key = local.bucket_name
  secret_key = local.secret_key
  policy     = rustfs_policy.policy.name
  status     = "enabled"

  lifecycle {
    ignore_changes = [secret_key]
    replace_triggered_by = [
      terraform_data.secret_rotation,
      terraform_data.user_replacement
    ]
  }
}

resource "terraform_data" "secret_rotation" {
  input = local.secret_key
}

resource "terraform_data" "user_replacement" {
  input = local.bucket_name
}

resource "vault_kv_secret_v2" "s3_creds" {
  count = var.use_openbao ? 1 : 0
  mount = "internal"
  name  = "s3/${local.bucket_name}"

  data_json = jsonencode({
    AWS_ACCESS_KEY_ID     = local.bucket_name
    AWS_SECRET_ACCESS_KEY = random_password.s3_secret_key[0].result
  })

  depends_on = [rustfs_user.user]
}
