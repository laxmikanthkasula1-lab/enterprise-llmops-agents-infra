# Enterprise LLMOps & Multi-Step Agent Platform (Layer 3)

**Layer 3 (`enterprise-llmops-agents-infra`)** is the agentic runtime, observability, and automated evaluation tier of a 3-repository Enterprise AI Platform on AWS. It dynamically discovers Layer 1 (AI Gateway) and Layer 2 (Hybrid RAG) via AWS Systems Manager Parameter Store inside an air-gapped VPC (`10.20.0.0/16`).

## End-to-End 3-Layer Platform Architecture

```mermaid
flowchart TB
    subgraph CI["GitHub Actions CI/CD (OIDC)"]
        GHA["Ragas Quality Gate Workflow"]
    end

    subgraph VPC["Air-Gapped Enterprise VPC (10.20.0.0/16)"]
        SSM["AWS SSM Parameter Store<br/>/platform/*"]

        subgraph L3["Layer 3: LLMOps & Agents (This Repo)"]
            AGENT_ALB["Internal Agent ALB"]
            AGENT["LangGraph Agent API<br/>(ECS Fargate)"]
            OTEL["OpenTelemetry Collector<br/>(Cloud Map :4318)"]
            LF_ALB["Internal Langfuse ALB"]
            LF["Self-Hosted Langfuse + PG16<br/>(ECS Fargate)"]
            EVAL["Ragas Eval Runner<br/>(Fargate Task)"]
            CW["CloudWatch Dashboard<br/>(Latency / CPU / FinOps)"]
        end

        subgraph L2["Layer 2: Hybrid RAG"]
            RAG_ALB["Internal Retrieval ALB"]
            RAG["FastAPI Retrieval API<br/>(pgvector + tsvector RRF)"]
        end

        subgraph L1["Layer 1: AI Gateway"]
            GW_ALB["Internal Gateway ALB"]
            GW["LiteLLM Proxy + Fallback<br/>(ECS Fargate + Guardrails)"]
        end
    end

    GHA -->|"aws ecs run-task"| EVAL
    SSM -.->|"Dynamic Discovery"| L3
    AGENT_ALB --> AGENT
    AGENT -->|"1. Retrieve Context"| RAG_ALB --> RAG
    AGENT -->|"2. Synthesize + Fallback"| GW_ALB --> GW
    AGENT -->|"OTLP Traces"| OTEL --> LF
    LF_ALB --> LF
    EVAL -->|"Invoke Golden Queries"| AGENT_ALB
    EVAL -->|"Judge & Embed"| GW_ALB
    EVAL -->|"Push Ragas Scores"| LF_ALB
```

## Automated Ragas CI Quality Gate Flow

```mermaid
sequenceDiagram
    autonumber
    actor Dev as Pull Request (GitHub)
    participant GHA as GitHub Actions (OIDC)
    participant ECR as Amazon ECR
    participant Fargate as Ragas Eval Task (Private VPC)
    participant Agent as LangGraph Agent ALB
    participant GW as LiteLLM Judge (Layer 1)
    participant LF as Self-Hosted Langfuse

    Dev->>GHA: Open / update PR to main
    GHA->>ECR: Build & push eval-runner image
    GHA->>Fargate: aws ecs run-task (private subnets)
    Fargate->>Fargate: Load golden_dataset.json

    loop For Each Golden Query
        Fargate->>Agent: POST /v1/agent/invoke
        Agent-->>Fargate: Answer, retrieved_contexts, trace_id
    end

    Fargate->>GW: Score Faithfulness, Relevancy & Precision
    GW-->>Fargate: Ragas metric scores
    Fargate->>LF: Push per-trace Ragas scores
    Fargate->>Fargate: Validate scores >= thresholds (0.75 / 0.70)

    alt Any Metric Below Threshold or NaN
        Fargate-->>GHA: Exit Code 1 (Logs in CloudWatch)
        GHA-->>Dev: Block PR Merge (Quality Gate FAILED)
    else All Metrics Pass
        Fargate-->>GHA: Exit Code 0 (Scorecard Logged)
        GHA-->>Dev: Approve Check (Quality Gate PASSED)
    end
```

## Platform Layers & Cross-Repo Contracts

1. **Layer 1 — `enterprise-ai-gateway-infra`**: Air-gapped VPC (`10.20.0.0/16`), VPC Interface Endpoints (ECR, Secrets Manager, CloudWatch Logs), LiteLLM on ECS Fargate with model fallback, Redis cache, Cognito auth, and Guardrails.
2. **Layer 2 — `enterprise-hybrid-rag-infra`**: Event-driven S3 + EventBridge + SQS ingestion pipeline, RDS PostgreSQL 16 (`pgvector` + `tsvector` RRF), and FastAPI Retrieval API behind an internal ALB.
3. **Layer 3 — `enterprise-llmops-agents-infra` (This Repository)**:
   - **Self-Hosted Observability (`modules/observability`)**: Langfuse v2 paired with a healthy PostgreSQL 16 sidecar container and an OpenTelemetry Collector registered via AWS Cloud Map (`otel-collector.llmops.prod.internal:4318`).
   - **Multi-Step LangGraph Agent (`modules/agent-runtime`, `src/agent-api`)**: FastAPI + LangGraph state machine (`plan_query -> retrieve_context -> synthesize_answer`) instrumented with OTLP HTTP spans and Langfuse trace logging.
   - **Automated Ragas Quality Gate (`modules/eval-pipeline`, `src/eval-runner`)**: Evaluates `faithfulness`, `answer_relevancy`, and `context_precision` against a golden dataset inside the private VPC and fails CI on threshold regressions.
   - **FinOps & Operations (`modules/dashboards`, `scripts/`)**: CloudWatch latency/resource/billing dashboard plus in-VPC load, chaos, and safe shutdown scripts.

## Deployment Order & Cross-Repo Dependencies

Because Layer 3 dynamically resolves VPC networking, security groups, and internal ALB endpoints from SSM Parameter Store, deploy and tear down the 3-repo stack in strict order:

- **Deploy Order**: `Layer 1 (AI Gateway)` -> `Layer 2 (Hybrid RAG)` -> `Layer 3 (LLMOps & Agents)`
- **Destroy Order**: `Layer 3 (LLMOps & Agents)` -> `Layer 2 (Hybrid RAG)` -> `Layer 1 (AI Gateway)`

### Quick Deploy (Layer 3)

```bash
cd environments/prod
terraform init
terraform apply -auto-approve
```

## Automated Ragas CI Quality Gate

Pull requests targeting `main` trigger `.github/workflows/ragas-quality-gate.yml`, which authenticates via AWS OIDC, builds the `eval-runner` image, and executes an ephemeral Fargate task inside the private `10.20.0.0/16` subnets:

| Ragas Metric | Minimum Threshold | Evaluation Source |
| :--- | :---: | :--- |
| **Faithfulness** | `>= 0.75` | LiteLLM Judge vs. Retrieved Contexts |
| **Answer Relevancy** | `>= 0.75` | LiteLLM Judge + Embeddings vs. Query |
| **Context Precision** | `>= 0.70` | LiteLLM Judge vs. Golden Ground Truth |

Scores are pushed directly to **Langfuse** and printed to CloudWatch Logs (`/ecs/ent-llmops-prod-eval-runner`). If any metric falls below threshold, the workflow exits with code `1` and blocks the merge.

## FinOps, Load & Chaos Verification

- **CloudWatch Observability Dashboard (`ent-llmops-prod-observability`)**: Tracks Agent ALB p50/p95/p99 latency, HTTP 5XX errors, ECS Fargate CPU/memory utilization, and estimated AWS billing charges.
- **In-VPC Load & Chaos Verification**: Run `python scripts/verify_load_and_chaos.py` inside a private subnet task to validate concurrent agent throughput and ECS Fargate automatic task recovery.
- **Idle Cost Optimization**: Scale ECS service `desired_count` to `0` across Layers 1–3 when idle to pause Fargate compute spend while keeping VPC endpoints and schemas warm.

========================================
Live Verification Summary (All 3 Layers)
========================================

• Automated Ragas Quality Gate: faithfulness: 0.8200 (>= 0.75), answer_relevancy: 0.8628 (>= 0.75), context_precision: 0.8194 (>= 0.70) — PASSED (exit 0)
• Concurrent Load Test (12 requests, concurrency=4): 12/12 Success (0 Errors) | p50: 2,236.3 ms | p95: 2,581.0 ms | p99: 2,598.7 ms
• Chaos Engineering Fault Injection: Terminated live task 98f3194702e04698ab5ca97a69e35bf4 -> ECS Fargate automatically provisioned and passed health checks for replacement task cf06f4b4b4184c5783c2fad04d24fcfb in 61.8s.




## End-to-End 3-Repo Request & Observability Flow

```mermaid
sequenceDiagram
    autonumber
    actor Client as Internal Client / CI Gate
    participant AgentALB as Agent ALB (Layer 3)
    participant Agent as LangGraph Agent (Fargate)
    participant RAG as Retrieval API (Layer 2)
    participant PG as RDS pgvector + tsvector
    participant GW as LiteLLM Gateway (Layer 1)
    participant Redis as ElastiCache Redis
    participant BR as Bedrock Guardrails
    participant OTEL as OTEL Collector (Cloud Map)
    participant LF as Self-Hosted Langfuse

    Client->>AgentALB: POST /v1/agent/invoke
    AgentALB->>Agent: Forward query & top_k
    Agent->>Agent: plan_query (intent & retrieval check)

    rect rgb(235, 245, 255)
        Note over Agent,PG: Layer 2: Hybrid RAG Retrieval
        Agent->>RAG: POST /v1/retrieve
        RAG->>RAG: Embed query (BAAI/bge-large-en-v1.5)
        RAG->>PG: Cosine HNSW + GIN tsvector RRF
        PG-->>RAG: Top-K ranked chunks
        RAG-->>Agent: Grounded contexts + scores
    end

    rect rgb(240, 253, 244)
        Note over Agent,BR: Layer 1: AI Gateway & FinOps
        Agent->>GW: POST /v1/chat/completions
        GW->>Redis: Lookup prompt cache
        alt Cache Hit
            Redis-->>GW: Cached completion
        else Cache Miss
            GW->>BR: InvokeModel + ApplyGuardrail
            BR-->>GW: Masked, grounded response
            GW->>Redis: Store response in cache
        end
        GW-->>Agent: Synthesized answer + citations
    end

    par Async Telemetry Export
        Agent->>OTEL: Export OTLP HTTP spans (:4318)
        OTEL->>LF: Persist traces & latency metrics
    end

    Agent-->>Client: HTTP 200 OK (answer, contexts, trace_id)
```

## Author

- **Laxmikanth Kasula** — Cloud & AI Platform Engineer
- **GitHub**: [laxmikanthkasula1-lab](https://github.com)