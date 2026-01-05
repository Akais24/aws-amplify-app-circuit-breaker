# =============================================================================
# Basic Example: AWS Amplify App Circuit Breaker
# =============================================================================
#
# This example demonstrates how to use the Amplify Circuit Breaker module
# to automatically delete Amplify branches when costs exceed a threshold.
#
# Prerequisites:
# 1. An existing AWS Amplify app
# 2. AWS credentials configured
# 3. Billing alerts enabled in your AWS account
#    (Go to Billing Dashboard -> Billing Preferences -> Receive Billing Alerts)
#
# =============================================================================

terraform {
  required_version = ">= 1.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

# Configure AWS Provider
provider "aws" {
  region = var.aws_region

  # Note: For CloudWatch billing metrics, you must use us-east-1 region
  # The alarm must be created in us-east-1 to monitor billing metrics
  # See: https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/monitor_estimated_charges_with_cloudwatch.html
}

# =============================================================================
# Module Usage
# =============================================================================

module "amplify_circuit_breaker" {
  source = "../.."

  # AWS Configuration
  aws_region = var.aws_region

  # Amplify App Configuration
  amplify_app_id     = var.amplify_app_id
  amplify_app_name   = var.amplify_app_name
  amplify_app_region = var.amplify_app_region  # Can be different from aws_region

  # Branches to delete when alarm triggers
  # List all branches that should be deleted to stop costs
  branch_names = var.branch_names

  # Cost Configuration
  # When Amplify service costs exceed this amount (USD), branches will be deleted
  cost_threshold = var.cost_threshold

  # Alarm Configuration (optional)
  alarm_evaluation_periods = 1      # Number of periods to evaluate
  alarm_period             = 21600  # 6 hours in seconds

  # Lambda Configuration (optional)
  lambda_timeout              = 60  # seconds
  cloudwatch_log_retention_days = 7   # days

  # Enable/disable alarm (useful for testing)
  enable_alarm = var.enable_alarm

  # Tags
  tags = {
    Environment = "production"
    Project     = "cost-management"
    ManagedBy   = "terraform"
  }
}

# =============================================================================
# Outputs
# =============================================================================

output "alarm_arn" {
  description = "ARN of the CloudWatch billing alarm"
  value       = module.amplify_circuit_breaker.cloudwatch_alarm_arn
}

output "alarm_name" {
  description = "Name of the CloudWatch billing alarm"
  value       = module.amplify_circuit_breaker.cloudwatch_alarm_name
}

output "lambda_function_name" {
  description = "Name of the Lambda function"
  value       = module.amplify_circuit_breaker.lambda_function_name
}

output "lambda_log_group" {
  description = "CloudWatch Log Group for Lambda logs"
  value       = module.amplify_circuit_breaker.lambda_log_group_name
}

output "sns_topic_arn" {
  description = "ARN of the SNS topic for notifications"
  value       = module.amplify_circuit_breaker.sns_topic_arn
}

output "configuration_summary" {
  description = "Summary of the circuit breaker configuration"
  value = {
    amplify_app_id    = module.amplify_circuit_breaker.amplify_app_id
    monitored_branches = module.amplify_circuit_breaker.monitored_branch_names
    cost_threshold    = "${module.amplify_circuit_breaker.cost_threshold} USD"
    alarm_enabled     = module.amplify_circuit_breaker.alarm_enabled
  }
}
