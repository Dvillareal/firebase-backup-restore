data "archive_file" "lambda" {
  type        = "zip"
  source_dir  = "${path.module}/lambda/backup_firebase"
  output_path = "${path.module}/.build/backup_firebase.zip"
}

resource "aws_lambda_function" "backup" {
  function_name    = "${var.name_prefix}-launcher"
  description      = "Launches an ephemeral runner that backs up the Firebase project to S3"
  filename         = data.archive_file.lambda.output_path
  source_code_hash = data.archive_file.lambda.output_base64sha256
  role             = aws_iam_role.lambda.arn
  handler          = "backup_firebase.handler"
  runtime          = "nodejs18.x"
  timeout          = 30

  environment {
    variables = {
      AMI_ID           = var.ami_id
      INSTANCE_TYPE    = var.instance_type
      SUBNET_ID        = var.subnet_id
      SECURITY_GROUP   = aws_security_group.runner.id
      IAM_PROFILE_ARN  = aws_iam_instance_profile.runner.arn
      BACKUP_BUCKET    = aws_s3_bucket.backup.bucket
      FIREBASE_PROJECT = var.firebase_project
      SSM_SA_PARAM     = var.ssm_sa_param
      BACKUP_RTDB      = tostring(var.backup_rtdb)
    }
  }
}

# -----------------------------------------------------------------------------
# Scheduled trigger
# -----------------------------------------------------------------------------
resource "aws_cloudwatch_event_rule" "schedule" {
  name                = "${var.name_prefix}-schedule"
  description         = "Scheduled Firebase backup"
  schedule_expression = var.schedule_expression
}

resource "aws_cloudwatch_event_target" "schedule" {
  rule = aws_cloudwatch_event_rule.schedule.name
  arn  = aws_lambda_function.backup.arn
}

resource "aws_lambda_permission" "events" {
  statement_id  = "AllowExecutionFromEventBridge"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.backup.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.schedule.arn
}
