terraform {
  required_version = ">= 1.11.0"
  required_providers {
    clickhousedbops = {
      source  = "ClickHouse/clickhousedbops"
      version = "~> 1.14"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
    time = {
      source  = "hashicorp/time"
      version = "~> 0.14"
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

data "vault_kv_secret_v2" "clickhouse_provisioning" {
  mount = "internal"
  name  = "clickhouse/provisioning"
}

provider "clickhousedbops" {
  host     = var.clickhouse_host
  port     = var.clickhouse_port
  protocol = "http"

  auth_config = {
    strategy = "basicauth"
    username = data.vault_kv_secret_v2.clickhouse_provisioning.data["CLICKHOUSE_USER"]
    password = data.vault_kv_secret_v2.clickhouse_provisioning.data["CLICKHOUSE_PASSWORD"]
  }
}
