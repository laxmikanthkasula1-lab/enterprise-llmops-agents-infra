import time
from typing import Any
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel, Field
from opentelemetry.instrumentation.fastapi import FastAPIInstrumentor
from app.config import settings
from app.graph import agent_graph

app = FastAPI(title="Enterprise LangGraph Agent API", version="1.0.0")
FastAPIInstrumentor.instrument_app(app)


class InvokeRequest(BaseModel):
    query: str = Field(..., min_length=1)
    top_k: int = Field(default=5, ge=1, le=20)


class InvokeResponse(BaseModel):
    answer: str
    contexts: list[dict[str, Any]]
    model_used: str
    trace_id: str
    latency_ms: dict[str, float]


@app.get("/health")
async def health():
    return {"status": "ok", "service": settings.app_name, "environment": settings.environment}


@app.post("/v1/agent/invoke", response_model=InvokeResponse)
async def invoke_agent(req: InvokeRequest):
    t0 = time.perf_counter()
    try:
        result = await agent_graph.ainvoke(
            {
                "query": req.query,
                "top_k": req.top_k,
                "needs_retrieval": True,
                "contexts": [],
                "answer": "",
                "model_used": settings.primary_model,
                "latency_ms": {},
                "trace_id": "",
            }
        )
    except Exception as exc:
        raise HTTPException(status_code=502, detail=f"Agent execution failed: {repr(exc)}") from exc

    latency = dict(result.get("latency_ms", {}))
    latency["total_ms"] = round((time.perf_counter() - t0) * 1000, 2)

    return InvokeResponse(
        answer=result["answer"],
        contexts=result.get("contexts", []),
        model_used=result.get("model_used", settings.primary_model),
        trace_id=result.get("trace_id", ""),
        latency_ms=latency,
    )
