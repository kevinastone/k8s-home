resource "vault_mount" "internal" {
  path        = "internal"
  type        = "kv"
  description = "In-cluster internal secrets managed by OpenTofu and ESO"

  options = {
    version = "2"
  }
}

resource "vault_policy" "external_secrets" {
  name = "external-secrets"

  policy = <<-EOP
    path "internal/data/*" {
      capabilities = ["create", "read", "update", "delete", "list"]
    }

    path "internal/metadata/*" {
      capabilities = ["create", "read", "update", "delete", "list"]
    }
  EOP
}

resource "vault_policy" "tf_runner" {
  name = "tf-runner"

  policy = <<-EOP
    path "internal/data/rustfs/root" {
      capabilities = ["read"]
    }

    path "internal/metadata/rustfs/root" {
      capabilities = ["read"]
    }

    path "internal/data/clickhouse/provisioning" {
      capabilities = ["read"]
    }

    path "internal/metadata/clickhouse/provisioning" {
      capabilities = ["read"]
    }

    # Temporary: allow tf-runner to refresh/delete legacy internal/clickhouse/<user> secrets during migration to clickhouse/users/*
    path "internal/data/clickhouse/*" {
      capabilities = ["read", "delete"]
    }

    path "internal/metadata/clickhouse/*" {
      capabilities = ["read", "delete"]
    }

    path "internal/data/clickhouse/users/*" {
      capabilities = ["create", "read", "update", "delete", "list"]
    }

    path "internal/metadata/clickhouse/users/*" {
      capabilities = ["create", "read", "update", "delete", "list"]
    }

    path "internal/data/s3/*" {
      capabilities = ["create", "read", "update", "delete", "list"]
    }

    path "internal/metadata/s3/*" {
      capabilities = ["create", "read", "update", "delete", "list"]
    }

    path "internal/data/media/*" {
      capabilities = ["create", "read", "update", "delete", "list"]
    }

    path "internal/metadata/media/*" {
      capabilities = ["create", "read", "update", "delete", "list"]
    }

    path "internal/data/homepage/*" {
      capabilities = ["create", "read", "update", "delete", "list"]
    }

    path "internal/metadata/homepage/*" {
      capabilities = ["create", "read", "update", "delete", "list"]
    }
  EOP
}

resource "vault_kubernetes_auth_backend_role" "external_secrets" {
  backend                          = "kubernetes"
  role_name                        = "external-secrets"
  bound_service_account_names      = ["external-secrets"]
  bound_service_account_namespaces = ["external-secrets"]
  token_policies                   = [vault_policy.external_secrets.name]
  token_ttl                        = 3600
}

resource "vault_kubernetes_auth_backend_role" "tf_runner" {
  backend                          = "kubernetes"
  role_name                        = "tf-runner"
  bound_service_account_names      = ["tf-runner"]
  bound_service_account_namespaces = ["*"]
  token_policies                   = [vault_policy.tf_runner.name]
  token_ttl                        = 900
}
