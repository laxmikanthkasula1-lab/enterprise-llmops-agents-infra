variable "name_prefix" {
  type = string
}

variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "ecs_cluster_name" {
  type = string
}

variable "agent_alb_arn_suffix" {
  type = string
}

variable "langfuse_alb_arn_suffix" {
  type = string
}
