variable "mount" {
  description = "KV v2 mount path (e.g., internal)"
  type        = string
}

variable "read_paths" {
  description = "Secret paths under the mount granted read-only access"
  type        = list(string)
  default     = []
}

variable "write_paths" {
  description = "Secret paths under the mount granted full CRUD and list access"
  type        = list(string)
  default     = []
}
