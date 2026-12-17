terraform {
  required_version = ">= 1.10.0"
  required_providers {
    vault = {
      source  = "hashicorp/vault"
      version = "~> 5.0"
    }
  }
}

locals {
  read_capabilities  = ["read"]
  write_capabilities = ["create", "read", "update", "delete", "list"]

  rules = merge(concat(
    [{}],
    [
      for path in var.read_paths : {
        "${var.mount}/data/${path}"     = local.read_capabilities
        "${var.mount}/metadata/${path}" = local.read_capabilities
      }
    ],
    [
      for path in var.write_paths : {
        "${var.mount}/data/${path}"     = local.write_capabilities
        "${var.mount}/metadata/${path}" = local.write_capabilities
      }
    ],
  )...)
}

data "vault_policy_document" "this" {
  dynamic "rule" {
    for_each = local.rules
    content {
      path         = rule.key
      capabilities = rule.value
    }
  }
}
