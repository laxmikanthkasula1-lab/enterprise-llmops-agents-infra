terraform {
  required_version = ">= 1.10.0"

  backend "s3" {
    bucket       = "tfstate-enterprise-ai-platform-726701726025"
    key          = "llmops-agents/prod/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.80"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}
