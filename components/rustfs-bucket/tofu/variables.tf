variable "rustfs_server" {
  type        = string
  description = "RustFS server endpoint"
  default     = "rustfs-main.rustfs.svc.cluster.local:9000"
}

variable "openbao_server" {
  type        = string
  description = "OpenBao server endpoint"
  default     = "http://openbao-main.openbao.svc.cluster.local:8200"
}

variable "use_openbao" {
  type        = bool
  description = "Manage S3 credentials and rotation via OpenBao instead of ESO varsFrom"
  default     = false
}

variable "bucket_name" {
  type        = string
  description = "The name of the S3 bucket and IAM user (when use_openbao is true)"
  default     = null
}

variable "rotation_days" {
  type        = number
  description = "Number of days between automatic S3 secret key rotations"
  default     = 30
}

variable "RUSTFS_ACCESS_KEY" {
  type        = string
  description = "RustFS access key (root)"
  sensitive   = true
  default     = null
}

variable "RUSTFS_SECRET_KEY" {
  type        = string
  description = "RustFS secret key (root)"
  sensitive   = true
  default     = null
}

variable "AWS_ACCESS_KEY_ID" {
  type        = string
  description = "The name of the S3 bucket and IAM user"
  default     = null
}

variable "AWS_SECRET_ACCESS_KEY" {
  type        = string
  description = "The password/secret key for the IAM user"
  sensitive   = true
  default     = null
}

variable "force_destroy" {
  type        = bool
  description = "Allow Terraform to empty and destroy a non-empty bucket"
  default     = false
}
