output "tenant_role_arns" {
  description = "Per-namespace roles; each SecretStore uses its own namespace's role"
  value       = { for ns, r in aws_iam_role.tenant : ns => r.arn }
}

output "platform_role_arn" {
  value = aws_iam_role.platform.arn
}

output "tenant_writer_policy_arns" {
  description = "Attach to each team's writer role (CI or humans), never to ESO"
  value       = { for ns, p in aws_iam_policy.tenant_writer : ns => p.arn }
}
