# =============================================================================
# AWS Amplify App Circuit Breaker - Main Configuration
# =============================================================================

# Data source to get current AWS account ID
data "aws_caller_identity" "current" {}

# Data source to get current AWS region
data "aws_region" "current" {}

# =============================================================================
# CloudWatch Billing Alarm
# =============================================================================

resource "aws_cloudwatch_metric_alarm" "amplify_cost_alarm" {
  alarm_name          = "${var.amplify_app_name}-cost-threshold-alarm"
  alarm_description   = "Alarm when AWS Amplify costs exceed ${var.cost_threshold} USD"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = var.alarm_evaluation_periods
  metric_name         = "EstimatedCharges"
  namespace           = "AWS/Billing"
  period              = var.alarm_period
  statistic           = "Maximum"
  threshold           = var.cost_threshold
  treat_missing_data  = "notBreaching"

  # Filter by Amplify service
  dimensions = {
    ServiceName = "AWS Amplify"
    Currency    = "USD"
  }

  # Actions when alarm triggers
  alarm_actions = [aws_sns_topic.circuit_breaker_topic.arn]
  ok_actions    = []

  # Enable/disable alarm
  actions_enabled = var.enable_alarm

  tags = merge(
    var.tags,
    {
      Name        = "${var.amplify_app_name}-cost-alarm"
      ManagedBy   = "Terraform"
      Purpose     = "AmplifyCircuitBreaker"
      AmplifyApp  = var.amplify_app_name
      AmplifyAppId = var.amplify_app_id
    }
  )
}

# =============================================================================
# SNS Topic for Alarm Notifications
# =============================================================================

resource "aws_sns_topic" "circuit_breaker_topic" {
  name = "${var.amplify_app_name}-circuit-breaker-topic"

  tags = merge(
    var.tags,
    {
      Name        = "${var.amplify_app_name}-circuit-breaker-topic"
      ManagedBy   = "Terraform"
      Purpose     = "AmplifyCircuitBreaker"
      AmplifyApp  = var.amplify_app_name
    }
  )
}

# SNS Topic Policy to allow CloudWatch to publish
resource "aws_sns_topic_policy" "circuit_breaker_topic_policy" {
  arn = aws_sns_topic.circuit_breaker_topic.arn

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowCloudWatchToPublish"
        Effect = "Allow"
        Principal = {
          Service = "cloudwatch.amazonaws.com"
        }
        Action   = "SNS:Publish"
        Resource = aws_sns_topic.circuit_breaker_topic.arn
        Condition = {
          StringEquals = {
            "aws:SourceAccount" = data.aws_caller_identity.current.account_id
          }
        }
      }
    ]
  })
}

# SNS Topic Subscription to Lambda
resource "aws_sns_topic_subscription" "lambda_subscription" {
  topic_arn = aws_sns_topic.circuit_breaker_topic.arn
  protocol  = "lambda"
  endpoint  = aws_lambda_function.branch_deleter.arn
}

# =============================================================================
# Lambda Function for Branch Deletion
# =============================================================================

# Archive Lambda function code
data "archive_file" "lambda_zip" {
  type        = "zip"
  source_dir  = "${path.module}/lambda"
  output_path = "${path.module}/.terraform/lambda_function.zip"
}

# Lambda function
resource "aws_lambda_function" "branch_deleter" {
  filename         = data.archive_file.lambda_zip.output_path
  function_name    = "${var.amplify_app_name}-branch-deleter"
  role            = aws_iam_role.lambda_execution_role.arn
  handler         = "handler.lambda_handler"
  source_code_hash = data.archive_file.lambda_zip.output_base64sha256
  runtime         = "python3.12"
  timeout         = var.lambda_timeout
  memory_size     = 128

  environment {
    variables = {
      AMPLIFY_APP_ID = var.amplify_app_id
      BRANCH_NAMES   = jsonencode(var.branch_names)
    }
  }

  tags = merge(
    var.tags,
    {
      Name        = "${var.amplify_app_name}-branch-deleter"
      ManagedBy   = "Terraform"
      Purpose     = "AmplifyCircuitBreaker"
      AmplifyApp  = var.amplify_app_name
    }
  )

  depends_on = [
    aws_cloudwatch_log_group.lambda_log_group,
    aws_iam_role_policy_attachment.lambda_basic_execution,
    aws_iam_role_policy_attachment.lambda_amplify_access
  ]
}

# Lambda permission to allow SNS to invoke
resource "aws_lambda_permission" "allow_sns_invoke" {
  statement_id  = "AllowExecutionFromSNS"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.branch_deleter.function_name
  principal     = "sns.amazonaws.com"
  source_arn    = aws_sns_topic.circuit_breaker_topic.arn
}

# =============================================================================
# CloudWatch Logs for Lambda
# =============================================================================

resource "aws_cloudwatch_log_group" "lambda_log_group" {
  name              = "/aws/lambda/${var.amplify_app_name}-branch-deleter"
  retention_in_days = var.cloudwatch_log_retention_days

  tags = merge(
    var.tags,
    {
      Name        = "${var.amplify_app_name}-lambda-logs"
      ManagedBy   = "Terraform"
      Purpose     = "AmplifyCircuitBreaker"
      AmplifyApp  = var.amplify_app_name
    }
  )
}

# =============================================================================
# IAM Role and Policies for Lambda
# =============================================================================

# Lambda execution role
resource "aws_iam_role" "lambda_execution_role" {
  name = "${var.amplify_app_name}-lambda-execution-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "lambda.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })

  tags = merge(
    var.tags,
    {
      Name        = "${var.amplify_app_name}-lambda-role"
      ManagedBy   = "Terraform"
      Purpose     = "AmplifyCircuitBreaker"
      AmplifyApp  = var.amplify_app_name
    }
  )
}

# Attach AWS managed policy for basic Lambda execution (CloudWatch Logs)
resource "aws_iam_role_policy_attachment" "lambda_basic_execution" {
  role       = aws_iam_role.lambda_execution_role.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

# Custom policy for Amplify access
resource "aws_iam_policy" "lambda_amplify_access" {
  name        = "${var.amplify_app_name}-lambda-amplify-access"
  description = "Allow Lambda to delete Amplify branches"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "amplify:GetBranch",
          "amplify:DeleteBranch"
        ]
        Resource = "arn:aws:amplify:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:apps/${var.amplify_app_id}/branches/*"
      },
      {
        Effect = "Allow"
        Action = [
          "amplify:ListBranches"
        ]
        Resource = "arn:aws:amplify:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:apps/${var.amplify_app_id}"
      }
    ]
  })

  tags = merge(
    var.tags,
    {
      Name        = "${var.amplify_app_name}-amplify-policy"
      ManagedBy   = "Terraform"
      Purpose     = "AmplifyCircuitBreaker"
      AmplifyApp  = var.amplify_app_name
    }
  )
}

# Attach custom Amplify policy to Lambda role
resource "aws_iam_role_policy_attachment" "lambda_amplify_access" {
  role       = aws_iam_role.lambda_execution_role.name
  policy_arn = aws_iam_policy.lambda_amplify_access.arn
}
