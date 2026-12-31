output "backup_bucket" {
  value       = aws_s3_bucket.backup.bucket
  description = "S3 bucket where backup artifacts are stored."
}

output "kms_key_arn" {
  value       = aws_kms_key.backup.arn
  description = "KMS key used to encrypt backups."
}

output "lambda_function" {
  value       = aws_lambda_function.backup.function_name
  description = "Lambda that launches the backup runner."
}

output "schedule" {
  value       = aws_cloudwatch_event_rule.schedule.schedule_expression
  description = "Backup schedule expression."
}
