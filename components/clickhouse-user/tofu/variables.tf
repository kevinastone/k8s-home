variable "clickhouse_host" {
  type        = string
  description = "ClickHouse server hostname"
  default     = "clickhouse.clickhouse.svc.cluster.local"
}

variable "clickhouse_port" {
  type        = number
  description = "ClickHouse HTTP port"
  default     = 8123
}

variable "openbao_server" {
  type        = string
  description = "OpenBao server endpoint"
  default     = "http://openbao-main.openbao.svc.cluster.local:8200"
}

variable "username" {
  type        = string
  description = "The ClickHouse username to create and store in OpenBao"
}

variable "database" {
  type        = string
  description = "The ClickHouse database to grant privileges on"
  default     = "metrics"
}

variable "privileges" {
  type        = list(string)
  description = "ClickHouse privileges to grant on the database"
  default     = ["SELECT"]
}

variable "rotation_days" {
  type        = number
  description = "Number of days between automatic ClickHouse password rotations"
  default     = 30
}
