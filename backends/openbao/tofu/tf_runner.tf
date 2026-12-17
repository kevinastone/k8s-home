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

resource "vault_kubernetes_auth_backend_role" "tf_runner" {
  backend                          = "kubernetes"
  role_name                        = "tf-runner"
  bound_service_account_names      = ["tf-runner"]
  bound_service_account_namespaces = ["*"]
  token_policies                   = [vault_policy.tf_runner.name]
  token_ttl                        = 900
}
