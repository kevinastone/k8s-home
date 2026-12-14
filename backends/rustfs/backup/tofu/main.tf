resource "time_rotating" "backup_creds" {
  rotation_days = var.rotation_days
}

resource "random_password" "backup_secret_key" {
  length  = 32
  special = false

  keepers = {
    rotation = time_rotating.backup_creds.id
  }
}

resource "rustfs_policy" "backup_readonly" {
  name = "${var.access_key}-readonly"
  statement = [
    {
      action = [
        "s3:ListAllMyBuckets",
        "s3:GetBucketLocation",
        "s3:ListBucket",
      ]
      effect   = "Allow"
      resource = ["arn:aws:s3:::*"]
    },
    {
      action = [
        "s3:GetObject",
        "s3:GetObjectVersion",
      ]
      effect   = "Allow"
      resource = ["arn:aws:s3:::*/*"]
    },
  ]
}

locals {
  access_key = "${var.access_key}-${substr(sha256(time_rotating.backup_creds.id), 0, 6)}"
}

resource "rustfs_user" "backup" {
  access_key = local.access_key
  secret_key = random_password.backup_secret_key.result
  policy     = rustfs_policy.backup_readonly.name
  status     = "enabled"

  lifecycle {
    create_before_destroy = true
    ignore_changes        = [secret_key]
    replace_triggered_by = [
      terraform_data.secret_rotation,
      terraform_data.user_replacement,
    ]
  }
}

resource "terraform_data" "secret_rotation" {
  input = random_password.backup_secret_key.result
}

resource "terraform_data" "user_replacement" {
  input = var.access_key
}

resource "vault_kv_secret_v2" "backup_creds" {
  mount = "internal"
  name  = "s3/${var.access_key}"

  data_json = jsonencode({
    AWS_ACCESS_KEY_ID     = rustfs_user.backup.access_key
    AWS_SECRET_ACCESS_KEY = random_password.backup_secret_key.result
  })
}
