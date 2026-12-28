data "aws_region" "current" {}

resource "aws_ecr_repository" "agent_api" {
  name                 = "${var.name_prefix}-agent-api"
  image_tag_mutability = "MUTABLE"
  force_delete         = true
}

resource "aws_cloudwatch_log_group" "agent_api" {
  name              = "/ecs/${var.name_prefix}-agent-api"
  retention_in_days = 14
}

resource "aws_security_group" "alb" {
  name        = "${var.name_prefix}-agent-alb-sg"
  description = "Allow internal VPC traffic to Agent API ALB"
  vpc_id      = var.vpc_id

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_security_group" "ecs" {
  name        = "${var.name_prefix}-agent-ecs-sg"
  description = "Allow ALB traffic to Agent API Fargate tasks"
  vpc_id      = var.vpc_id

  ingress {
    from_port       = 8000
    to_port         = 8000
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_lb" "agent" {
  name               = "${var.name_prefix}-agent-alb"
  internal           = true
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = var.private_app_subnet_ids
}

resource "aws_lb_target_group" "agent" {
  name        = "${var.name_prefix}-agent-tg"
  port        = 8000
  protocol    = "HTTP"
  vpc_id      = var.vpc_id
  target_type = "ip"

  health_check {
    path                = "/health"
    healthy_threshold   = 2
    unhealthy_threshold = 3
    timeout             = 5
    interval            = 30
    matcher             = "200"
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.agent.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.agent.arn
  }
}

resource "aws_iam_role" "ecs_execution" {
  name = "${var.name_prefix}-agent-exec-role"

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
  name = "${var.name_prefix}-agent-secrets-policy"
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

resource "aws_iam_role" "ecs_task" {
  name = "${var.name_prefix}-agent-task-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_ecs_task_definition" "agent_api" {
  family                   = "${var.name_prefix}-agent-api"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = "512"
  memory                   = "1024"
  execution_role_arn       = aws_iam_role.ecs_execution.arn
  task_role_arn            = aws_iam_role.ecs_task.arn

  container_definitions = jsonencode([
    {
      name      = "agent-api"
      image     = "${aws_ecr_repository.agent_api.repository_url}:${var.image_tag}"
      essential = true
      portMappings = [{
        containerPort = 8000
        protocol      = "tcp"
      }]
      environment = [
        { name = "ENVIRONMENT", value = var.environment },
        { name = "GATEWAY_BASE_URL", value = "http://${var.gateway_alb_dns_name}" },
        { name = "RAG_BASE_URL", value = "http://${var.rag_alb_dns_name}" },
        { name = "LANGFUSE_HOST", value = "http://${var.langfuse_alb_dns_name}" },
        { name = "OTEL_EXPORTER_OTLP_ENDPOINT", value = var.otel_internal_endpoint }
      ]
      secrets = [
        { name = "GATEWAY_API_KEY", valueFrom = var.gateway_master_key_secret_arn },
        { name = "LANGFUSE_SECRETS_JSON", valueFrom = var.langfuse_secrets_arn }
      ]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.agent_api.name
          "awslogs-region"        = data.aws_region.current.name
          "awslogs-stream-prefix" = "agent-api"
        }
      }
    }
  ])
}

resource "aws_ecs_service" "agent_api" {
  name            = "${var.name_prefix}-agent-api"
  cluster         = var.ecs_cluster_id
  task_definition = aws_ecs_task_definition.agent_api.arn
  desired_count   = 1
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = var.private_app_subnet_ids
    security_groups  = [aws_security_group.ecs.id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.agent.arn
    container_name   = "agent-api"
    container_port   = 8000
  }

  depends_on = [aws_lb_listener.http]
}
