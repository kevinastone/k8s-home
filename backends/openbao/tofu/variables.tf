variable "openbao_server" {
  type        = string
  description = "OpenBao server endpoint"
  default     = "http://openbao-main.openbao.svc.cluster.local:8200"
}
