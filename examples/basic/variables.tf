# =============================================================================
# Variables for Basic Example
# =============================================================================

variable "aws_region" {
  description = "AWS region for Circuit Breaker resources (must be us-east-1 for billing metrics)"
  type        = string
  default     = "us-east-1"
}

variable "amplify_app_region" {
  description = "AWS region where your Amplify app is deployed (can be different from Circuit Breaker region)"
  type        = string
  default     = "us-east-1"

  # Example: "ap-northeast-2" for Seoul, "eu-west-1" for Ireland
}

variable "amplify_app_id" {
  description = "The unique ID of your Amplify app (e.g., d1a2b3c4d5e6f7)"
  type        = string

  # Example: d1a2b3c4d5e6f7
  # Find this in Amplify Console -> Your App -> App Settings -> General
}

variable "amplify_app_name" {
  description = "A friendly name for your Amplify app"
  type        = string

  # Example: my-awesome-app
}

variable "branch_names" {
  description = "List of branch names to delete when cost threshold is exceeded"
  type        = list(string)

  # Example: ["dev", "staging", "feature-branch"]
  # Note: Consider keeping production branches out of this list
  default = ["dev"]
}

variable "cost_threshold" {
  description = "Cost threshold in USD for Amplify service"
  type        = number

  # Example: 50 (will trigger alarm when Amplify costs exceed $50)
  default = 50
}

variable "enable_alarm" {
  description = "Enable or disable the CloudWatch alarm"
  type        = bool
  default     = true
}
