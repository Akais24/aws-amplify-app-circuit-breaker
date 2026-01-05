variable "aws_region" {
  description = "AWS region where Circuit Breaker resources will be created (must be us-east-1 for billing metrics)"
  type        = string
  default     = "us-east-1"
}

variable "amplify_app_region" {
  description = "AWS region where the Amplify app is deployed (can be different from Circuit Breaker region)"
  type        = string
  default     = "us-east-1"

  validation {
    condition     = can(regex("^[a-z]{2}-[a-z]+-[0-9]{1}$", var.amplify_app_region))
    error_message = "Must be a valid AWS region (e.g., us-east-1, ap-northeast-2, eu-west-1)"
  }
}

variable "amplify_app_id" {
  description = "The unique ID of the Amplify app"
  type        = string

  validation {
    condition     = can(regex("^d[a-z0-9]+$", var.amplify_app_id))
    error_message = "Amplify app ID must start with 'd' followed by alphanumeric characters"
  }
}

variable "amplify_app_name" {
  description = "The name of the Amplify app (used for tagging and naming resources)"
  type        = string
}

variable "branch_names" {
  description = "List of Amplify branch names to delete when cost threshold is exceeded"
  type        = list(string)

  validation {
    condition     = length(var.branch_names) > 0
    error_message = "At least one branch name must be specified"
  }
}

variable "cost_threshold" {
  description = "Cost threshold in USD. Alarm triggers when Amplify service costs exceed this amount"
  type        = number

  validation {
    condition     = var.cost_threshold > 0
    error_message = "Cost threshold must be greater than 0"
  }
}

variable "alarm_evaluation_periods" {
  description = "Number of periods over which to evaluate the alarm"
  type        = number
  default     = 1

  validation {
    condition     = var.alarm_evaluation_periods > 0
    error_message = "Evaluation periods must be greater than 0"
  }
}

variable "alarm_period" {
  description = "Period in seconds over which the specified statistic is applied (must be multiple of 60)"
  type        = number
  default     = 21600 # 6 hours

  validation {
    condition     = var.alarm_period >= 60 && var.alarm_period % 60 == 0
    error_message = "Alarm period must be at least 60 seconds and a multiple of 60"
  }
}

variable "cloudwatch_log_retention_days" {
  description = "Number of days to retain CloudWatch logs for Lambda function"
  type        = number
  default     = 7

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1827, 3653], var.cloudwatch_log_retention_days)
    error_message = "Invalid log retention days. Must be one of: 1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1827, 3653"
  }
}

variable "lambda_timeout" {
  description = "Lambda function timeout in seconds"
  type        = number
  default     = 60

  validation {
    condition     = var.lambda_timeout > 0 && var.lambda_timeout <= 900
    error_message = "Lambda timeout must be between 1 and 900 seconds"
  }
}

variable "tags" {
  description = "Common tags to apply to all resources"
  type        = map(string)
  default     = {}
}

variable "enable_alarm" {
  description = "Enable or disable the CloudWatch alarm (useful for testing)"
  type        = bool
  default     = true
}
