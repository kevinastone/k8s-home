resource "vault_mount" "internal" {
  path        = "internal"
  type        = "kv"
  description = "In-cluster internal secrets managed by OpenTofu and ESO"

  options = {
    version = "2"
  }
}
