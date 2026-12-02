output "vault_name" {
  value = aws_backup_vault.primary.name
}

output "dr_vault_arn" {
  value = aws_backup_vault.dr.arn
}

output "backup_role_arn" {
  value = aws_iam_role.backup.arn
}

output "instance_id" {
  value = aws_instance.app.id
}

output "instance_arn" {
  value = aws_instance.app.arn
}

output "table_arn" {
  value = aws_dynamodb_table.orders.arn
}
