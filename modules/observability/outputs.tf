output "ecs_cluster_id" {
  value = aws_ecs_cluster.main.id
}

output "ecs_cluster_name" {
  value = aws_ecs_cluster.main.name
}

output "langfuse_ecr_url" {
  value = aws_ecr_repository.langfuse.repository_url
}

output "otel_ecr_url" {
  value = aws_ecr_repository.otel_collector.repository_url
}

output "langfuse_alb_dns_name" {
  value = aws_lb.langfuse.dns_name
}

output "otel_internal_endpoint" {
  value = "http://otel-collector.llmops.${var.environment}.internal:4318"
}
output "langfuse_secrets_arn" {
  value = aws_secretsmanager_secret.langfuse_secrets.arn
}

output "langfuse_alb_arn_suffix" {
  value = aws_lb.langfuse.arn_suffix
}
