module "discovery" {
  source      = "../../modules/platform_discovery"
  environment = var.environment
}

module "observability" {
  source                   = "../../modules/observability"
  project_prefix           = var.project_prefix
  environment              = var.environment
  aws_region               = var.aws_region
  vpc_id                   = module.discovery.vpc_id
  vpc_cidr                 = module.discovery.vpc_cidr
  private_app_subnet_ids   = module.discovery.private_app_subnet_ids
  private_data_subnet_ids  = module.discovery.private_data_subnet_ids
  langfuse_image_tag       = var.langfuse_image_tag
  otel_collector_image_tag = var.otel_collector_image_tag
}

module "agent_runtime" {
  source = "../../modules/agent-runtime"

  name_prefix                   = "ent-llmops-${var.environment}"
  environment                   = var.environment
  vpc_id                        = module.discovery.vpc_id
  vpc_cidr                      = module.discovery.vpc_cidr
  private_app_subnet_ids        = module.discovery.private_app_subnet_ids
  ecs_cluster_id                = module.observability.ecs_cluster_id
  gateway_alb_dns_name          = module.discovery.gateway_alb_dns_name
  gateway_master_key_secret_arn = module.discovery.gateway_master_key_secret_arn
  rag_alb_dns_name              = module.discovery.retrieval_alb_dns_name
  langfuse_alb_dns_name         = module.observability.langfuse_alb_dns_name
  langfuse_secrets_arn          = module.observability.langfuse_secrets_arn
  otel_internal_endpoint        = module.observability.otel_internal_endpoint
}

module "eval_pipeline" {
  source = "../../modules/eval-pipeline"

  name_prefix                   = "ent-llmops-${var.environment}"
  environment                   = var.environment
  vpc_id                        = module.discovery.vpc_id
  private_app_subnet_ids        = module.discovery.private_app_subnet_ids
  gateway_alb_dns_name          = module.discovery.gateway_alb_dns_name
  gateway_master_key_secret_arn = module.discovery.gateway_master_key_secret_arn
  agent_alb_dns_name            = module.agent_runtime.agent_alb_dns_name
  langfuse_alb_dns_name         = module.observability.langfuse_alb_dns_name
  langfuse_secrets_arn          = module.observability.langfuse_secrets_arn
}

module "dashboards" {
  source = "../../modules/dashboards"

  name_prefix             = "ent-llmops-${var.environment}"
  aws_region              = var.aws_region
  ecs_cluster_name        = module.observability.ecs_cluster_name
  agent_alb_arn_suffix    = module.agent_runtime.agent_alb_arn_suffix
  langfuse_alb_arn_suffix = module.observability.langfuse_alb_arn_suffix
}
