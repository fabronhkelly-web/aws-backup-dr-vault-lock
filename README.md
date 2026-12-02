# AWS Backup Disaster Recovery with Vault Lock and a Measured Restore Test

Backups you haven't restored are a hope, not a plan. This project protects a server and a database with AWS Backup, makes the backups **immutable** and **cross-region**, then **simulates data loss and measures the actual restore time**.

> Part of a cloud security portfolio: [Golden AMI](https://github.com/fabronhkelly-web/rhel9-golden-ami-pipeline) · [SSM fleet](https://github.com/fabronhkelly-web/aws-ssm-fleet-management) · [Auto-remediation](https://github.com/fabronhkelly-web/aws-security-auto-remediation) · [Backup & DR](https://github.com/fabronhkelly-web/aws-backup-dr-vault-lock) · [Landing zone](https://github.com/fabronhkelly-web/aws-landing-zone-nist) · [RHEL 9 STIG](https://github.com/fabronhkelly-web/rhel9-stig-hardening) · [Ansible](https://github.com/fabronhkelly-web/rhel9-ansible-project) · [IdM](https://github.com/fabronhkelly-web/rhel9-idm-lab)

| Piece | Implementation |
|---|---|
| Coverage | Tag-based selection: anything tagged `backup=daily` is protected automatically |
| Schedule / RPO | Daily 05:00 UTC, 7-day retention → RPO 24 h |
| Immutability | Vault Lock (governance mode, 1–35 day retention), so deletion is blocked even for administrators |
| Geographic redundancy | Every backup copied to us-west-2 |
| Proof | Data deleted on purpose, then EC2 + DynamoDB restored; files verified with SHA-256 checksums |

## Results
Run on December 2, 2026 (us-east-1, DR copies in us-west-2). Full table: [`docs/restore-results.md`](docs/restore-results.md).

| Test | Result |
|---|---|
| On-demand backups | EC2 server **~7 min**, DynamoDB table **2.8 min**, both COMPLETED |
| Cross-region copies | Both recovery points **COMPLETED in us-west-2** (`dr-lab-vault-west`) |
| **Ransomware test** | As a full administrator, `delete-recovery-point` was **denied**: *"RecoveryPoint cannot be deleted or updated (Backup vault configured with Lock)"* |
| Simulated data loss | Order `1003` deleted from the live `dr-orders` table |
| **Measured RTO** | **EC2: 1.4 minutes · DynamoDB: 6.3 minutes** |
| **RPO** | **24 hours** (daily backup at 05:00 UTC) |
| Database verified | `dr-orders-restored` contains all three orders, **including the deleted 1003** |
| Server verified | On the restored instance (new instance ID), `/data/proof.txt` still carries the original boot time (14:01:26Z, before the backup) and `sha256sum -c` reports **`/data/records.txt: OK`**, so the files are bit-for-bit intact |

### Evidence
| | |
|---|---|
| Terraform plan (23 to add) | ![plan](docs/screenshots/01-terraform-plan.png) |
| Apply complete | ![apply](docs/screenshots/01b-apply-complete.png) |
| Tag-based resource assignment | ![plan](docs/screenshots/02-backup-plan.png) |
| Vault Lock, governance mode, 1 day to 5 weeks | ![lock](docs/screenshots/03-vault-lock.png) |
| Backups completed, copies started | ![backups](docs/screenshots/04b-backups-completed-dynamodb.png) |
| Copies completed in us-west-2 | ![dr](docs/screenshots/05-dr-region-copies.png) |
| Vault Lock denies deletion by an administrator | ![denied](docs/screenshots/06-vault-lock-denied-delete.png) |
| Data loss: order 1003 gone | ![lost](docs/screenshots/07-data-lost.png) |
| Measured RTO | ![rto](docs/screenshots/08-restore-rto.png) |
| Database restored, 1003 back | ![db](docs/screenshots/09-db-restored.png) |
| Server restored, checksum OK | ![server](docs/screenshots/10-server-restored-checksum-ok.png) |

## Governance vs compliance mode
Governance mode can be removed by a sufficiently privileged user (used here so the lab can be torn down). Compliance mode, set with `changeable_for_days`, becomes permanent after its grace period: nobody, including AWS, can shorten retention or delete the vault.

## Run it
```
terraform -chdir=terraform init; terraform -chdir=terraform apply
powershell -ExecutionPolicy Bypass -File .\scripts\backup-now.ps1
powershell -ExecutionPolicy Bypass -File .\scripts\restore-test.ps1
```
Teardown: `scripts/teardown.ps1`

## Issues hit and fixes
| Issue | Cause | Fix |
|---|---|---|
| (Caught in code review) The server and the **restored** server would never reach Systems Manager, so the restored data could not be checked over Session Manager | The instance launched into the default VPC, and this account's default subnets assign no public IPs (found in the golden AMI project); with no NAT, the SSM agent has no route out | Gave the lab its own VPC with a subnet that assigns public IPs. The security group still has zero inbound rules. The restored server comes back into the same subnet, so it can reach SSM too |
| (Caught in code review) The restore test could have **passed while proving nothing** | If a restored instance runs the original user-data script again (a new instance ID makes cloud-init treat it as a first boot), the script rewrote `/data/proof.txt` and regenerated `records.txt` and its checksum, so `sha256sum -c` would succeed on brand-new data | Made the script write the proof data only once: if `/data/proof.txt` already exists, it exits without touching `/data`. **What the test actually showed:** the restored instance came back without user data (no `/var/log/dr-lab-boot.log`), so the guard was not exercised in this run; the proof file's original timestamp (14:01:26Z, before the backup) shows the data is the restored copy either way. The guard stays as a defense for restores or AMI launches that do carry user data |

