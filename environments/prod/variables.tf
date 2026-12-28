variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "environment" {
  type    = string
  default = "prod"
}

variable "project_prefix" {
  type    = string
  default = "ent-llmops"
}

variable "langfuse_image_tag" {
  type    = string
  default = "2"
}

variable "otel_collector_image_tag" {
  type    = string
  default = "0.116.1"
}
