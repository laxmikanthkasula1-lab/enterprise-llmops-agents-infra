data "aws_ssm_parameter" "vpc_id" {
  name = "/platform/ai-gateway/${var.environment}/vpc_id"
}

data "aws_ssm_parameter" "vpc_cidr" {
  name = "/platform/ai-gateway/${var.environment}/vpc_cidr"
}

data "aws_ssm_parameter" "private_app_subnet_ids" {
  name = "/platform/ai-gateway/${var.environment}/private_app_subnet_ids"
}

data "aws_ssm_parameter" "private_data_subnet_ids" {
  name = "/platform/ai-gateway/${var.environment}/private_data_subnet_ids"
}

data "aws_ssm_parameter" "gateway_alb_dns" {
  name = "/platform/ai-gateway/${var.environment}/internal_alb_dns_name"
}

data "aws_ssm_parameter" "gateway_master_key_arn" {
  name = "/platform/ai-gateway/${var.environment}/master_key_secret_arn"
}

data "aws_ssm_parameter" "cognito_user_pool_id" {
  name = "/platform/ai-gateway/${var.environment}/cognito_user_pool_id"
}

data "aws_ssm_parameter" "retrieval_alb_dns" {
  name = "/platform/hybrid-rag/${var.environment}/retrieval_alb_dns_name"
}
