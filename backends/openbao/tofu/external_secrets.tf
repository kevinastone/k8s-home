module "external_secrets_policy" {
  source      = "./modules/kv-policy"
  mount       = vault_mount.internal.path
  write_paths = ["*"]
}

resource "vault_policy" "external_secrets" {
  name   = "external-secrets"
  policy = module.external_secrets_policy.hcl
}

resource "vault_kubernetes_auth_backend_role" "external_secrets" {
  backend                          = "kubernetes"
  role_name                        = "external-secrets"
  bound_service_account_names      = ["external-secrets"]
  bound_service_account_namespaces = ["external-secrets"]
  token_policies                   = [vault_policy.external_secrets.name]
  token_ttl                        = 3600
}
