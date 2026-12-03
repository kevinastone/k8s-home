variable "rustfs_server" {
  type        = string
  description = "RustFS server endpoint"
  default     = "rustfs-main.rustfs.svc.cluster.local:9000"
}

variable "RUSTFS_ACCESS_KEY" {
  type        = string
  description = "RustFS root access key"
  sensitive   = true
}

variable "RUSTFS_SECRET_KEY" {
  type        = string
  description = "RustFS root secret key"
  sensitive   = true
}

variable "AWS_ACCESS_KEY_ID" {
  type        = string
  description = "IAM access key for the backup reader"
}

variable "AWS_SECRET_ACCESS_KEY" {
  type        = string
  description = "IAM secret key for the backup reader"
  sensitive   = true
}
