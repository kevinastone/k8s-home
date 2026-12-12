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

variable "access_key" {
  type        = string
  description = "IAM access key for the backup reader"
  default     = "rustfs-backup"
}

variable "rotation_days" {
  type        = number
  description = "Number of days between automatic backup secret key rotations"
  default     = 30
}
