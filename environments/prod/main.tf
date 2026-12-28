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
