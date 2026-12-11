terraform {
  required_version = ">= 1.10.0"
  required_providers {
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
    rustfs = {
      source  = "caberdo/rustfs"
      version = "~> 0.11"
    }
    time = {
      source  = "hashicorp/time"
      version = "~> 0.12"
    }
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
      role = "tf-runner"
      jwt  = trimspace(file("/var/run/secrets/kubernetes.io/serviceaccount/token"))
    }
  }
}

data "vault_kv_secret_v2" "rustfs_root" {
  count = var.use_openbao ? 1 : 0
  mount = "internal"
  name  = "rustfs/root"
}

provider "rustfs" {
  endpoint   = var.rustfs_server
  access_key = var.use_openbao ? data.vault_kv_secret_v2.rustfs_root[0].data["RUSTFS_ACCESS_KEY"] : var.RUSTFS_ACCESS_KEY
  secret_key = var.use_openbao ? data.vault_kv_secret_v2.rustfs_root[0].data["RUSTFS_SECRET_KEY"] : var.RUSTFS_SECRET_KEY
}
