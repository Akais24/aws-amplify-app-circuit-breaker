# =============================================================================
# Outputs
# =============================================================================

output "cloudwatch_alarm_name" {
  description = "Name of the CloudWatch billing alarm (use for testing: aws cloudwatch set-alarm-state)"
  value       = aws_cloudwatch_metric_alarm.amplify_cost_alarm.alarm_name
}

output "sns_topic_arn" {
  description = "ARN of the SNS topic (use to add email/Slack notifications: aws sns subscribe)"
  value       = aws_sns_topic.circuit_breaker_topic.arn
}

output "lambda_function_name" {
  description = "Name of the Lambda function (use for testing and invoking)"
  value       = aws_lambda_function.branch_deleter.function_name
}

output "lambda_log_group_name" {
  description = "CloudWatch Log Group name (use: aws logs tail <name> --follow)"
  value       = aws_cloudwatch_log_group.lambda_log_group.name
}
