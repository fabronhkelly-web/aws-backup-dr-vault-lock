# Deletes restored copies, then the vaults (with their recovery points), plan, server and table.
# Removing the GOVERNANCE-mode lock is what allows the recovery points to be deleted before they expire.
if (Test-Path scripts\.restored.txt) {
  foreach ($line in Get-Content scripts\.restored.txt) {
    $type, $arn = $line -split ",", 2
    if ($type -eq "EC2" -and $arn -match "instance/(i-[0-9a-f]+)") { $iid = $Matches[1]; aws ec2 terminate-instances --instance-ids $iid --query "TerminatingInstances[].CurrentState.Name" --output text; Write-Host "Waiting for $iid to terminate..."; aws ec2 wait instance-terminated --instance-ids $iid }
    if ($type -eq "DynamoDB") { aws dynamodb delete-table --table-name dr-orders-restored --query TableDescription.TableStatus --output text }
  }
}
terraform -chdir=terraform destroy -auto-approve
Remove-Item scripts\.recovery-points.txt, scripts\.restored.txt, scripts\.meta.json -ErrorAction SilentlyContinue
Write-Host "Vaults left (should be none named dr-lab-*):"
aws backup list-backup-vaults --query "BackupVaultList[].BackupVaultName" --output text
aws backup list-backup-vaults --region us-west-2 --query "BackupVaultList[].BackupVaultName" --output text
