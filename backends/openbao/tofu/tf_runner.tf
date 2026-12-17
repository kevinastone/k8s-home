module "tf_runner_policy" {
  source = "./modules/kv-policy"
  mount  = vault_mount.internal.path

  read_paths = [
    "rustfs/root",
    "clickhouse/provisioning",
  ]

  write_paths = [
    "clickhouse/users/*",
    "s3/*",
    "media/*",
    "homepage/*",
  ]
}

resource "vault_policy" "tf_runner" {
  name   = "tf-runner"
  policy = module.tf_runner_policy.hcl
}

resource "vault_kubernetes_auth_backend_role" "tf_runner" {
  backend                          = "kubernetes"
  role_name                        = "tf-runner"
  bound_service_account_names      = ["tf-runner"]
  bound_service_account_namespaces = ["*"]
  token_policies                   = [vault_policy.tf_runner.name]
  token_ttl                        = 900
}
