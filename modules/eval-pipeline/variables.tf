variable "name_prefix" {
  type = string
}

variable "environment" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "private_app_subnet_ids" {
  type = list(string)
}

variable "gateway_alb_dns_name" {
  type = string
}

variable "gateway_master_key_secret_arn" {
  type = string
}

variable "agent_alb_dns_name" {
  type = string
}

variable "langfuse_alb_dns_name" {
  type = string
}

variable "langfuse_secrets_arn" {
  type = string
}

variable "image_tag" {
  type    = string
  default = "latest"
}
