output "eval_ecr_url" {
  value = aws_ecr_repository.eval_runner.repository_url
}

output "eval_task_definition_arn" {
  value = aws_ecs_task_definition.eval_runner.arn
}

output "eval_security_group_id" {
  value = aws_security_group.eval_task.id
}
