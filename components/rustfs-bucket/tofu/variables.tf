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

variable "bucket_name" {
  type        = string
  description = "The name of the S3 bucket and IAM user"
}

variable "rotation_days" {
  type        = number
  description = "Number of days between automatic S3 secret key rotations"
  default     = 30
}

variable "force_destroy" {
  type        = bool
  description = "Allow Terraform to empty and destroy a non-empty bucket"
  default     = false
}
