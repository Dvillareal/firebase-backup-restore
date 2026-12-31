variable "region" {
  type        = string
  default     = "us-east-1"
  description = "AWS region to deploy into."
}

variable "name_prefix" {
  type        = string
  default     = "firebase-backup"
  description = "Prefix used to name all resources and the S3 bucket. Must be globally unique enough for the bucket."
}

variable "firebase_project" {
  type        = string
  description = "The Firebase project id to back up (e.g. my-app-prod)."
}

variable "ssm_sa_param" {
  type        = string
  description = "Name of the SSM Parameter Store SecureString holding the Firebase service-account JSON. Create this yourself; it is never stored in Terraform."
}

variable "backup_rtdb" {
  type        = bool
  default     = false
  description = "Also export the Realtime Database in each backup."
}

variable "schedule_expression" {
  type        = string
  default     = "cron(0 8 * * ? *)"
  description = "EventBridge schedule for the backup (default 08:00 UTC daily)."
}

variable "subnet_id" {
  type        = string
  description = "ID of a subnet with outbound internet access (NAT or public) for the backup runner."
}

variable "vpc_id" {
  type        = string
  description = "VPC ID in which to create the backup runner's security group."
}

variable "ami_id" {
  type        = string
  description = "AMI for the backup runner (an Ubuntu image in your region)."
}

variable "instance_type" {
  type        = string
  default     = "t3.medium"
  description = "Instance type for the ephemeral backup runner."
}

variable "backup_retention_days" {
  type        = number
  default     = 90
  description = "Days to retain backup objects before lifecycle expiration (0 disables expiration)."
}
