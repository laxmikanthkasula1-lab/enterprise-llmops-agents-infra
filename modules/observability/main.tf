locals {
  name_prefix = "${var.project_prefix}-${var.environment}"
}

# 1. Private ECR Repositories (Air-Gapped Image Mirroring)
resource "aws_ecr_repository" "langfuse" {
  name                 = "${local.name_prefix}-langfuse"
  image_tag_mutability = "MUTABLE"
  force_delete         = true

  image_scanning_configuration {
    scan_on_push = true
  }
}

resource "aws_ecr_repository" "otel_collector" {
  name                 = "${local.name_prefix}-otel-collector"
  image_tag_mutability = "MUTABLE"
  force_delete         = true

  image_scanning_configuration {
    scan_on_push = true
  }
}

# 2. Zero-Trust VPC Security Groups
resource "aws_security_group" "langfuse_alb" {
  name        = "${local.name_prefix}-langfuse-alb-sg"
  description = "Internal ALB for Langfuse UI and OTLP HTTP ingestion"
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

resource "aws_security_group" "langfuse_ecs" {
  name        = "${local.name_prefix}-langfuse-ecs-sg"
  description = "Langfuse Fargate tasks"
  vpc_id      = var.vpc_id

  ingress {
    from_port       = 3000
    to_port         = 3000
    protocol        = "tcp"
    security_groups = [aws_security_group.langfuse_alb.id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_security_group" "langfuse_rds" {
  name        = "${local.name_prefix}-langfuse-rds-sg"
  description = "PostgreSQL 16 for Langfuse"
  vpc_id      = var.vpc_id

  ingress {
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [aws_security_group.langfuse_ecs.id]
  }
}

resource "aws_security_group" "otel_ecs" {
  name        = "${local.name_prefix}-otel-ecs-sg"
  description = "OpenTelemetry Collector Fargate service"
  vpc_id      = var.vpc_id

  ingress {
    description = "OTLP gRPC"
    from_port   = 4317
    to_port     = 4317
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  ingress {
    description = "OTLP HTTP"
    from_port   = 4318
    to_port     = 4318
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

# 3. Secrets & RDS PostgreSQL 16
resource "random_password" "db_password" {
  length  = 24
  special = false
}

resource "random_password" "nextauth_secret" {
  length  = 32
  special = false
}

resource "random_password" "langfuse_salt" {
  length  = 32
  special = false
}

resource "aws_secretsmanager_secret" "langfuse_secrets" {
  name                    = "/platform/llmops/${var.environment}/langfuse-secrets"
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "langfuse_secrets" {
  secret_id = aws_secretsmanager_secret.langfuse_secrets.id
  secret_string = jsonencode({
    DB_PASSWORD     = random_password.db_password.result
    DATABASE_URL    = "postgresql://langfuse:${random_password.db_password.result}@127.0.0.1:5432/langfuse"
    NEXTAUTH_SECRET = random_password.nextauth_secret.result
    SALT            = random_password.langfuse_salt.result
  })
}

# 4. Internal ALB & Cloud Map Service Discovery
resource "aws_lb" "langfuse" {
  name               = "${local.name_prefix}-langfuse-alb"
  internal           = true
  load_balancer_type = "application"
  security_groups    = [aws_security_group.langfuse_alb.id]
  subnets            = var.private_app_subnet_ids
}

resource "aws_lb_target_group" "langfuse" {
  name        = "${local.name_prefix}-langfuse-tg"
  port        = 3000
  protocol    = "HTTP"
  vpc_id      = var.vpc_id
  target_type = "ip"

  health_check {
    path                = "/api/public/health"
    healthy_threshold   = 2
    unhealthy_threshold = 3
    interval            = 30
  }
}

resource "aws_lb_listener" "langfuse_http" {
  load_balancer_arn = aws_lb.langfuse.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.langfuse.arn
  }
}

resource "aws_service_discovery_private_dns_namespace" "llmops" {
  name = "llmops.${var.environment}.internal"
  vpc  = var.vpc_id
}

resource "aws_service_discovery_service" "otel" {
  name = "otel-collector"

  dns_config {
    namespace_id = aws_service_discovery_private_dns_namespace.llmops.id

    dns_records {
      ttl  = 10
      type = "A"
    }
  }
}

# 5. ECS Cluster, IAM Roles & Fargate Services
resource "aws_ecs_cluster" "main" {
  name = "${local.name_prefix}-cluster"

  setting {
    name  = "containerInsights"
    value = "enabled"
  }
}

resource "aws_cloudwatch_log_group" "langfuse" {
  name              = "/ecs/${local.name_prefix}-langfuse"
  retention_in_days = 14
}

resource "aws_cloudwatch_log_group" "otel" {
  name              = "/ecs/${local.name_prefix}-otel-collector"
  retention_in_days = 14
}

resource "aws_iam_role" "ecs_task_execution" {
  name = "${local.name_prefix}-ecs-exec-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "ecs_exec_managed" {
  role       = aws_iam_role.ecs_task_execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

resource "aws_iam_role_policy" "ecs_exec_secrets" {
  name = "read-langfuse-secrets"
  role = aws_iam_role.ecs_task_execution.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["secretsmanager:GetSecretValue"]
      Resource = [aws_secretsmanager_secret.langfuse_secrets.arn]
    }]
  })
}

resource "aws_ecs_task_definition" "langfuse" {
  family                   = "${local.name_prefix}-langfuse"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = "1024"
  memory                   = "2048"
  execution_role_arn       = aws_iam_role.ecs_task_execution.arn

  container_definitions = jsonencode([
    {
      name      = "postgres"
      image     = "726701726025.dkr.ecr.us-east-1726701726025.dkr.ecr.us-east-1.amazonaws.com/ent-llmops-prod-postgres:16-alpine"
      essential = true
      portMappings = [
        {
          containerPort = 5432
          protocol      = "tcp"
        }
      ]
      environment = [
        { name = "POSTGRES_USER", value = "langfuse" },
        { name = "POSTGRES_DB", value = "langfuse" }
      ]
      secrets = [
        {
          name      = "POSTGRES_PASSWORD"
          valueFrom = "${aws_secretsmanager_secret.langfuse_secrets.arn}:DB_PASSWORD::"
        }
      ]
      healthCheck = {
        command     = ["CMD-SHELL", "pg_isready -U langfuse -d langfuse"]
        interval    = 10
        timeout     = 5
        retries     = 5
        startPeriod = 10
      }
    },
    {
      name = "langfuse"
      dependsOn = [
        {
          containerName = "postgres"
          condition     = "HEALTHY"
        }
      ]
      image     = "${aws_ecr_repository.langfuse.repository_url}:${var.langfuse_image_tag}"
      essential = true
      portMappings = [{
        containerPort = 3000
        protocol      = "tcp"
      }]
      environment = [
        { name = "NEXTAUTH_URL", value = "http://${aws_lb.langfuse.dns_name}" },
        { name = "TELEMETRY_ENABLED", value = "false" },
        { name = "LANGFUSE_ENABLE_EXPERIMENTAL_FEATURES", value = "false" }
      ]
      secrets = [
        { name = "DATABASE_URL", valueFrom = "${aws_secretsmanager_secret.langfuse_secrets.arn}:DATABASE_URL::" },
        { name = "NEXTAUTH_SECRET", valueFrom = "${aws_secretsmanager_secret.langfuse_secrets.arn}:NEXTAUTH_SECRET::" },
        { name = "SALT", valueFrom = "${aws_secretsmanager_secret.langfuse_secrets.arn}:SALT::" }
      ]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.langfuse.name
          "awslogs-region"        = var.aws_region
          "awslogs-stream-prefix" = "langfuse"
        }
      }
  }])
}

resource "aws_ecs_service" "langfuse" {
  name            = "${local.name_prefix}-langfuse"
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.langfuse.arn
  desired_count   = 1
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = var.private_app_subnet_ids
    security_groups  = [aws_security_group.langfuse_ecs.id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.langfuse.arn
    container_name   = "langfuse"
    container_port   = 3000
  }

  depends_on = [aws_lb_listener.langfuse_http]
}

resource "aws_ecs_task_definition" "otel" {
  family                   = "${local.name_prefix}-otel-collector"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = "1024"
  memory                   = "2048"
  execution_role_arn       = aws_iam_role.ecs_task_execution.arn

  container_definitions = jsonencode([{
    name      = "otel-collector"
    image     = "${aws_ecr_repository.otel_collector.repository_url}:${var.otel_collector_image_tag}"
    essential = true
    portMappings = [
      { containerPort = 4317, protocol = "tcp" },
      { containerPort = 4318, protocol = "tcp" }
    ]
    environment = [
      { name = "LANGFUSE_ENDPOINT", value = "http://${aws_lb.langfuse.dns_name}/api/public/otel" }
    ]
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = aws_cloudwatch_log_group.otel.name
        "awslogs-region"        = var.aws_region
        "awslogs-stream-prefix" = "otel"
      }
    }
  }])
}

resource "aws_ecs_service" "otel" {
  name            = "${local.name_prefix}-otel-collector"
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.otel.arn
  desired_count   = 1
  launch_type     = "FARGATE"
  network_configuration {
    subnets          = var.private_app_subnet_ids
    security_groups  = [aws_security_group.otel_ecs.id]
    assign_public_ip = false
  }
  service_registries {
    registry_arn = aws_service_discovery_service.otel.arn
  }
}