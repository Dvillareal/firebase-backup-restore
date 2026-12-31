# Firebase Backup & Restore

Scheduled, encrypted, restorable backups for a Firebase project — plus simple
scripts you can run by hand. Firebase has no built-in scheduled backup/restore
for Authentication or the Realtime Database, so this fills that gap.

There are two ways to use it:

1. **Scripts only** (`scripts/`) — run a backup or restore from your laptop or any
   CI runner. No AWS required.
2. **Scheduled on AWS** (`terraform/`) — a daily, encrypted backup to S3, fully
   managed by Terraform.

## What gets backed up

| Data                     | Backup                         | Restore                              |
|--------------------------|--------------------------------|--------------------------------------|
| Authentication users     | ✅ always                      | ✅ `auth:import`                      |
| Realtime Database        | ✅ opt-in (`BACKUP_RTDB=true`) | ✅ opt-in (`RESTORE_RTDB=true`)       |
| Cloud Firestore          | ✅ opt-in (export to GCS)      | ⚠️ manual `gcloud firestore import`  |
| Storage (files)          | ❌ not included                | —                                    |

Each backup is a single timestamped `.zip` containing the exported data and a
small `manifest.json`.

---

## 1. Scripts

### Prerequisites
- [`firebase-tools`](https://firebase.google.com/docs/cli) (`npm i -g firebase-tools`)
- `zip`/`unzip`
- A Firebase **service-account JSON** with the needed read/export roles
- For Firestore export: the `gcloud` CLI

### Back up
```bash
GOOGLE_APPLICATION_CREDENTIALS=/path/to/service-account.json \
  ./scripts/backup-firebase.sh my-app-prod ./backups
```
Options (environment variables):
- `BACKUP_RTDB=true` — also export the Realtime Database
- `BACKUP_FIRESTORE=true FIRESTORE_GCS_BUCKET=gs://your-bucket` — export Firestore

### Restore
```bash
GOOGLE_APPLICATION_CREDENTIALS=/path/to/service-account.json \
  ./scripts/restore-firebase.sh ./backups/my-app-prod-20260101_020000UTC.zip my-app-staging
```
The restore script **asks you to re-type the target project id** before writing.
Always restore into a non-production project first and verify.

---

## 2. Scheduled on AWS (Terraform)

### Architecture
```
EventBridge (cron)
      │  invokes
      ▼
   Lambda ──launches──► ephemeral EC2 runner
                              │  installs firebase-tools, reads the
                              │  service-account key from SSM, runs the
                              │  export, zips it
                              ▼
                    S3 bucket (versioned, KMS-encrypted, lifecycle-expired)
```
The runner terminates itself when it finishes, so you only pay for a few minutes
of compute per backup.

### Prerequisites
- An AWS account and the Terraform CLI (`>= 1.3`)
- A VPC **subnet with outbound internet** (NAT gateway, or a public subnet) and
  the VPC id
- An Ubuntu **AMI id** for your region
- The Firebase service-account JSON stored as an **SSM Parameter Store
  SecureString** (never committed, never in Terraform state):
  ```bash
  aws ssm put-parameter --name "/firebase-backup/service-account" \
    --type SecureString --value file://service-account.json
  ```

### Deploy
```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars   # fill in your values
terraform init
terraform apply
```
Outputs include the backup bucket name, KMS key, Lambda name, and schedule.

### Trigger a backup now (without waiting for the schedule)
```bash
aws lambda invoke --function-name firebase-backup-launcher /dev/stdout
```

---

## Security notes
- The service-account key lives only in SSM Parameter Store (encrypted) and is
  pulled onto the runner at backup time. It is never stored in this repo or in
  Terraform state.
- Backups are encrypted at rest with a dedicated KMS key (rotation enabled) and
  the bucket blocks all public access.
- Review the runner IAM policy before deploying — it is scoped to read the one
  SSM parameter, decrypt with the backup KMS key, and write to the backup bucket.

## Limitations & honesty
- This is a generalized reference derived from a system that ran in production
  for Authentication + Realtime Database backups. The Firestore and Storage paths
  are provided as opt-in/manual steps, not turnkey.
- Restoring Authentication users with passwords requires the matching
  `--hash-algo` and hash parameters from your project (`HASH_ALGO=` in the restore
  script). Users without passwords (OAuth providers) restore cleanly.
- Test the restore path on a throwaway project before you rely on it.

## License
MIT — see [LICENSE](LICENSE).
