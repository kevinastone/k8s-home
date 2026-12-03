resource "rustfs_policy" "backup_readonly" {
  name = "${var.AWS_ACCESS_KEY_ID}-readonly"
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

resource "rustfs_user" "backup" {
  access_key = var.AWS_ACCESS_KEY_ID
  secret_key = var.AWS_SECRET_ACCESS_KEY
  policy     = rustfs_policy.backup_readonly.name
  status     = "enabled"

  lifecycle {
    ignore_changes = [secret_key]
    replace_triggered_by = [
      terraform_data.secret_rotation,
      terraform_data.user_replacement,
    ]
  }
}

resource "terraform_data" "secret_rotation" {
  input = var.AWS_SECRET_ACCESS_KEY
}

resource "terraform_data" "user_replacement" {
  input = var.AWS_ACCESS_KEY_ID
}
