terraform {
  required_version = ">= 1.10.0"
  required_providers {
    vault = {
      source  = "hashicorp/vault"
      version = "~> 5.0"
    }
  }
}

provider "vault" {
  address          = var.openbao_server
  skip_child_token = true

  auth_login {
    path = "auth/kubernetes/login"
    parameters = {
      role = "openbao-admin"
      jwt  = trimspace(file("/var/run/secrets/kubernetes.io/serviceaccount/token"))
    }
  }
}
