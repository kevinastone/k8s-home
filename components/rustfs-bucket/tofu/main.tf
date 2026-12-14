resource "time_rotating" "s3_creds" {
  rotation_days = var.rotation_days
}

resource "random_password" "s3_secret_key" {
  length  = 32
  special = false

  keepers = {
    rotation = time_rotating.s3_creds.id
  }
}

resource "rustfs_bucket" "bucket" {
  name          = var.bucket_name
  force_destroy = var.force_destroy
}

resource "rustfs_policy" "policy" {
  name = var.bucket_name
  statement = [
    {
      action = ["s3:*"]
      effect = "Allow"
      resource = [
        "arn:aws:s3:::${var.bucket_name}",
        "arn:aws:s3:::${var.bucket_name}/*"
      ]
    }
  ]
}

locals {
  access_key = "${var.bucket_name}-${substr(sha256(time_rotating.s3_creds.id), 0, 6)}"
}

resource "rustfs_user" "user" {
  access_key = local.access_key
  secret_key = random_password.s3_secret_key.result
  policy     = rustfs_policy.policy.name
  status     = "enabled"

  lifecycle {
    create_before_destroy = true
    ignore_changes        = [secret_key]
    replace_triggered_by = [
      terraform_data.secret_rotation,
      terraform_data.user_replacement
    ]
  }
}

resource "terraform_data" "secret_rotation" {
  input = random_password.s3_secret_key.result
}

resource "terraform_data" "user_replacement" {
  input = var.bucket_name
}

resource "vault_kv_secret_v2" "s3_creds" {
  mount = "internal"
  name  = "s3/${var.bucket_name}"

  data_json = jsonencode({
    AWS_ACCESS_KEY_ID     = rustfs_user.user.access_key
    AWS_SECRET_ACCESS_KEY = random_password.s3_secret_key.result
  })
}
