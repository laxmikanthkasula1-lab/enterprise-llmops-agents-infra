output "langfuse_ecr_url" {
  value = module.observability.langfuse_ecr_url
}

output "otel_ecr_url" {
  value = module.observability.otel_ecr_url
}

output "langfuse_alb_dns_name" {
  value = module.observability.langfuse_alb_dns_name
}

output "otel_internal_endpoint" {
  value = module.observability.otel_internal_endpoint
}

output "agent_alb_dns_name" {
  value = module.agent_runtime.agent_alb_dns_name
}

output "agent_ecr_url" {
  value = module.agent_runtime.agent_ecr_url
}

output "eval_ecr_url" {
  value = module.eval_pipeline.eval_ecr_url
}

output "cloudwatch_dashboard_name" {
  value = module.dashboards.dashboard_name
}
