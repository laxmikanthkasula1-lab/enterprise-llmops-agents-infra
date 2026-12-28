output "vpc_id" {
  value = data.aws_ssm_parameter.vpc_id.value
}

output "vpc_cidr" {
  value = data.aws_ssm_parameter.vpc_cidr.value
}

output "private_app_subnet_ids" {
  value = split(",", data.aws_ssm_parameter.private_app_subnet_ids.value)
}

output "private_data_subnet_ids" {
  value = split(",", data.aws_ssm_parameter.private_data_subnet_ids.value)
}

output "gateway_alb_dns_name" {
  value = data.aws_ssm_parameter.gateway_alb_dns.value
}

output "gateway_master_key_secret_arn" {
  value = data.aws_ssm_parameter.gateway_master_key_arn.value
}

output "cognito_user_pool_id" {
  value = data.aws_ssm_parameter.cognito_user_pool_id.value
}

output "retrieval_alb_dns_name" {
  value = data.aws_ssm_parameter.retrieval_alb_dns.value
}
