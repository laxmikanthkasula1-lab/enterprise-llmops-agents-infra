data "aws_region" "current" {}

resource "aws_ecr_repository" "eval_runner" {
  name                 = "${var.name_prefix}-eval-runner"
  image_tag_mutability = "MUTABLE"
  force_delete         = true
}

resource "aws_cloudwatch_log_group" "eval_runner" {
  name              = "/ecs/${var.name_prefix}-eval-runner"
  retention_in_days = 14
}

resource "aws_security_group" "eval_task" {
  name        = "${var.name_prefix}-eval-runner-sg"
  description = "Outbound VPC access for ephemeral Ragas eval Fargate tasks"
  vpc_id      = var.vpc_id

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_iam_role" "ecs_execution" {
  name = "${var.name_prefix}-eval-exec-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "ecs_execution_base" {
  role       = aws_iam_role.ecs_execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

resource "aws_iam_role_policy" "ecs_secrets" {
  name = "${var.name_prefix}-eval-secrets-policy"
  role = aws_iam_role.ecs_execution.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = ["secretsmanager:GetSecretValue"]
      Resource = [
        var.gateway_master_key_secret_arn,
        var.langfuse_secrets_arn
      ]
    }]
  })
}

resource "aws_ecs_task_definition" "eval_runner" {
  family                   = "${var.name_prefix}-eval-runner"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = "1024"
  memory                   = "2048"
  execution_role_arn       = aws_iam_role.ecs_execution.arn

  container_definitions = jsonencode([
    {
      name      = "eval-runner"
      image     = "${aws_ecr_repository.eval_runner.repository_url}:${var.image_tag}"
      essential = true
      environment = [
        { name = "AGENT_BASE_URL", value = "http://${var.agent_alb_dns_name}" },
        { name = "GATEWAY_BASE_URL", value = "http://${var.gateway_alb_dns_name}" },
        { name = "LANGFUSE_HOST", value = "http://${var.langfuse_alb_dns_name}" }
      ]
      secrets = [
        { name = "GATEWAY_API_KEY", valueFrom = var.gateway_master_key_secret_arn },
        { name = "LANGFUSE_SECRETS_JSON", valueFrom = var.langfuse_secrets_arn }
      ]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.eval_runner.name
          "awslogs-region"        = data.aws_region.current.name
          "awslogs-stream-prefix" = "ragas"
        }
      }
    }
  ])
}
