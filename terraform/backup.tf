# ---------- Vaults ----------
resource "aws_backup_vault" "primary" {
  name          = "dr-lab-vault"
  force_destroy = true
}

# Vault Lock in GOVERNANCE mode: recovery points cannot be deleted early or kept past the max,
# even by an administrator, unless the lock itself is removed by someone allowed to. (Ransomware protection.)
# Adding changeable_for_days would make it COMPLIANCE mode: after that grace period NOBODY, not even AWS, can remove it.
resource "aws_backup_vault_lock_configuration" "primary" {
  backup_vault_name  = aws_backup_vault.primary.name
  min_retention_days = 1
  max_retention_days = 35
}

resource "aws_backup_vault" "dr" {
  provider      = aws.dr
  name          = "dr-lab-vault-west"
  force_destroy = true
}

# ---------- Service role ----------
resource "aws_iam_role" "backup" {
  name = "dr-lab-backup-service"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "backup.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

resource "aws_iam_role_policy_attachment" "backup" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForBackup"
}

resource "aws_iam_role_policy_attachment" "restore" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForRestores"
}

# Restoring the server re-attaches its instance profile, which needs PassRole on that one role
resource "aws_iam_role_policy" "pass_server_role" {
  name = "pass-server-role-on-restore"
  role = aws_iam_role.backup.id
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "iam:PassRole", Resource = aws_iam_role.server.arn }]
  })
}

# ---------- Plan: daily at 05:00 UTC, keep 7 days, copy every backup to us-west-2 ----------
resource "aws_backup_plan" "daily" {
  name = "dr-lab-daily"

  rule {
    rule_name         = "daily-with-dr-copy"
    target_vault_name = aws_backup_vault.primary.name
    schedule          = "cron(0 5 * * ? *)"
    start_window      = 60
    completion_window = 180

    lifecycle {
      delete_after = var.retention_days
    }

    copy_action {
      destination_vault_arn = aws_backup_vault.dr.arn
      lifecycle {
        delete_after = var.retention_days
      }
    }
  }
}

# Anything tagged backup=daily is protected automatically - new servers included
resource "aws_backup_selection" "tagged" {
  name         = "tag-backup-daily"
  plan_id      = aws_backup_plan.daily.id
  iam_role_arn = aws_iam_role.backup.arn

  selection_tag {
    type  = "STRINGEQUALS"
    key   = "backup"
    value = "daily"
  }
}
