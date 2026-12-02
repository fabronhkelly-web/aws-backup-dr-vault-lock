# On-demand backup of the server and the table, timed, then copied to the DR region (us-west-2).
# Run from the repo root.  Saves recovery point ARNs to scripts\.recovery-points.txt (git-ignored).
$vault   = terraform -chdir=terraform output -raw vault_name
$westArn = terraform -chdir=terraform output -raw dr_vault_arn
$role    = terraform -chdir=terraform output -raw backup_role_arn
$targets = [ordered]@{
  "EC2"      = (terraform -chdir=terraform output -raw instance_arn)
  "DynamoDB" = (terraform -chdir=terraform output -raw table_arn)
}
if (Test-Path scripts\.recovery-points.txt) { Remove-Item scripts\.recovery-points.txt }

foreach ($type in $targets.Keys) {
  $start = Get-Date
  $job = aws backup start-backup-job --backup-vault-name $vault --resource-arn $targets[$type] --iam-role-arn $role --lifecycle DeleteAfterDays=7 --query BackupJobId --output text
  Write-Host "$type backup job started: $job"
  do {
    Start-Sleep -Seconds 20
    $state = aws backup describe-backup-job --backup-job-id $job --query State --output text
    Write-Host "  $type backup: $state"
  } while ($state -in @("CREATED", "PENDING", "RUNNING"))
  $mins = [math]::Round(((Get-Date) - $start).TotalMinutes, 1)
  if ($state -ne "COMPLETED") { Write-Host "$type backup ended $state - check the AWS Backup console"; continue }
  $rp = aws backup describe-backup-job --backup-job-id $job --query RecoveryPointArn --output text
  Write-Host "$type backup COMPLETED in $mins minutes"
  Add-Content scripts\.recovery-points.txt "$type,$rp"
  $copy = aws backup start-copy-job --recovery-point-arn $rp --source-backup-vault-name $vault --destination-backup-vault-arn $westArn --iam-role-arn $role --lifecycle DeleteAfterDays=7 --query CopyJobId --output text
  Write-Host "  cross-region copy to us-west-2 started: $copy"
}
Write-Host "`nCopy jobs (check again in a few minutes until COMPLETED):"
aws backup list-copy-jobs --by-destination-vault-arn $westArn --query "CopyJobs[].[ResourceType,State]" --output table
