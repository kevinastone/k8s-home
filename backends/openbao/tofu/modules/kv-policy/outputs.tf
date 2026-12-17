output "hcl" {
  description = "Rendered OpenBao/Vault ACL policy document in HCL"
  value       = data.vault_policy_document.this.hcl
}
