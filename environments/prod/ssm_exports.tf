resource "aws_ssm_parameter" "langfuse_alb_dns" {
  name  = "/platform/llmops/${var.environment}/langfuse_alb_dns_name"
  type  = "String"
  value = module.observability.langfuse_alb_dns_name
}

resource "aws_ssm_parameter" "otel_endpoint" {
  name  = "/platform/llmops/${var.environment}/otel_internal_endpoint"
  type  = "String"
  value = module.observability.otel_internal_endpoint
}

resource "aws_ssm_parameter" "ecs_cluster_name" {
  name  = "/platform/llmops/${var.environment}/ecs_cluster_name"
  type  = "String"
  value = module.observability.ecs_cluster_name
}

resource "aws_ssm_parameter" "agent_alb_dns" {
  name  = "/platform/llmops-agents/${var.environment}/agent_alb_dns_name"
  type  = "String"
  value = module.agent_runtime.agent_alb_dns_name
}
