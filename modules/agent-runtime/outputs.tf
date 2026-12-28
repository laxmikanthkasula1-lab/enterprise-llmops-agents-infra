output "agent_ecr_url" {
  value = aws_ecr_repository.agent_api.repository_url
}

output "agent_alb_dns_name" {
  value = aws_lb.agent.dns_name
}

output "agent_service_name" {
  value = aws_ecs_service.agent_api.name
}

output "agent_alb_arn_suffix" {
  value = aws_lb.agent.arn_suffix
}
