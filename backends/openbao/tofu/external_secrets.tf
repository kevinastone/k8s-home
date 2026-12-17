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

resource "vault_kubernetes_auth_backend_role" "external_secrets" {
  backend                          = "kubernetes"
  role_name                        = "external-secrets"
  bound_service_account_names      = ["external-secrets"]
  bound_service_account_namespaces = ["external-secrets"]
  token_policies                   = [vault_policy.external_secrets.name]
  token_ttl                        = 3600
}
