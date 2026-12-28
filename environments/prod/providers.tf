provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = "enterprise-ai-platform"
      Layer       = "llmops-agents"
      Environment = var.environment
      ManagedBy   = "terraform"
    }
  }
}
