# Restores the server and the table from the recovery points made by backup-now.ps1 and measures the
# Recovery Time (RTO).  Writes docs\restore-results.md (no account IDs) as evidence.  Run from the repo root.
$vault = terraform -chdir=terraform output -raw vault_name
$role  = terraform -chdir=terraform output -raw backup_role_arn
if (-not (Test-Path scripts\.recovery-points.txt)) { Write-Host "Run scripts\backup-now.ps1 first."; exit 1 }
if (Test-Path scripts\.restored.txt) { Remove-Item scripts\.restored.txt }
$rows = @()

foreach ($line in Get-Content scripts\.recovery-points.txt) {
  $type, $rp = $line -split ",", 2
  $meta = aws backup get-recovery-point-restore-metadata --backup-vault-name $vault --recovery-point-arn $rp --query RestoreMetadata --output json | ConvertFrom-Json
  if ($type -eq "DynamoDB") {
    $meta | Add-Member -NotePropertyName targetTableName -NotePropertyValue "dr-orders-restored" -Force
  }
  if ($type -eq "EC2" -and $meta.PSObject.Properties.Name -contains "NetworkInterfaces" -and $meta.PSObject.Properties.Name -contains "SubnetId") {
    $meta.PSObject.Properties.Remove("NetworkInterfaces")   # the two can't be sent together
  }
  $meta | ConvertTo-Json -Compress | Set-Content -Encoding ascii scripts\.meta.json

  $start = Get-Date
  $job = aws backup start-restore-job --recovery-point-arn $rp --iam-role-arn $role --resource-type $type --metadata file://scripts/.meta.json --query RestoreJobId --output text
  Write-Host "$type restore job started: $job"
  do {
    Start-Sleep -Seconds 20
    $status = aws backup describe-restore-job --restore-job-id $job --query Status --output text
    Write-Host "  $type restore: $status"
  } while ($status -in @("PENDING", "RUNNING"))
  $mins = [math]::Round(((Get-Date) - $start).TotalMinutes, 1)
  $created = aws backup describe-restore-job --restore-job-id $job --query CreatedResourceArn --output text
  if ($status -ne "COMPLETED") {
    aws backup describe-restore-job --restore-job-id $job --query StatusMessage --output text
  }
  Add-Content scripts\.restored.txt "$type,$created"
  Write-Host "$type restore $status in $mins minutes"
  $rows += "| $type | $status | $mins minutes |"
}

$md = @("# Restore test results", "", "Tested $(Get-Date -Format 'yyyy-MM-dd HH:mm') local time.", "",
        "| Resource | Restore status | Measured RTO |", "| --- | --- | --- |") + $rows +
      @("", "RPO for the scheduled plan = 24 hours (daily backup at 05:00 UTC).")
$md | Set-Content -Encoding utf8 docs\restore-results.md
Get-Content docs\restore-results.md
