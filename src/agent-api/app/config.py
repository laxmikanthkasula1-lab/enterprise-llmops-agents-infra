import json
from pydantic_settings import BaseSettings


class Settings(BaseSettings):
    app_name: str = "enterprise-langgraph-agent"
    environment: str = "prod"
    gateway_base_url: str
    gateway_api_key: str
    primary_model: str = "gpt-4o-mini"
    fallback_model: str = "claude-3-haiku"
    rag_base_url: str
    otel_exporter_otlp_endpoint: str = "http://prod.internal"
    langfuse_host: str = ""
    langfuse_secrets_json: str = "{}"

    @property
    def langfuse_public_key(self) -> str:
        return json.loads(self.langfuse_secrets_json).get("PUBLIC_KEY", "")

    @property
    def langfuse_secret_key(self) -> str:
        return json.loads(self.langfuse_secrets_json).get("SECRET_KEY", "")


settings = Settings()
