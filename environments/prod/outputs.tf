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
