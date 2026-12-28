import asyncio
import json
import os
import sys
from datasets import Dataset
import httpx
from langchain_openai import ChatOpenAI, OpenAIEmbeddings
from langfuse import Langfuse
from ragas import evaluate
from ragas.metrics import Faithfulness, AnswerRelevancy, ContextPrecision

AGENT_BASE_URL = os.environ["AGENT_BASE_URL"].rstrip("/")
GATEWAY_BASE_URL = os.environ["GATEWAY_BASE_URL"].rstrip("/")
GATEWAY_API_KEY = os.environ["GATEWAY_API_KEY"]
LANGFUSE_HOST = os.environ.get("LANGFUSE_HOST", "").rstrip("/")
LANGFUSE_SECRETS = json.loads(os.environ.get("LANGFUSE_SECRETS_JSON", "{}"))
JUDGE_MODEL = os.environ.get("JUDGE_MODEL", "gpt-4o-mini")
EMBEDDING_MODEL = os.environ.get("EMBEDDING_MODEL", "text-embedding-3-small")

THRESHOLDS = {
    "faithfulness": float(os.environ.get("MIN_FAITHFULNESS", "0.75")),
    "answer_relevancy": float(os.environ.get("MIN_ANSWER_RELEVANCY", "0.75")),
    "context_precision": float(os.environ.get("MIN_CONTEXT_PRECISION", "0.70")),
}

async def collect_agent_runs(golden: list[dict]) -> list[dict]:
    records = []
    async with httpx.AsyncClient(timeout=60.0) as client:
        for item in golden:
            resp = await client.post(
                f"{AGENT_BASE_URL}/v1/agent/invoke",
                json={"query": item["question"], "top_k": 5},
            )
            resp.raise_for_status()
            body = resp.json()
            ctx_texts = [
                c.get("content") or c.get("text") or json.dumps(c)
                for c in body.get("contexts", [])
            ] or ["No context retrieved."]
            records.append(
                {
                    "user_input": item["question"],
                    "response": body["answer"],
                    "retrieved_contexts": ctx_texts,
                    "reference": item["ground_truth"],
                    "trace_id": body.get("trace_id", ""),
                }
            )
    return records

def push_scores_to_langfuse(records: list[dict], df_rows: list[dict]) -> None:
    pk = LANGFUSE_SECRETS.get("PUBLIC_KEY")
    sk = LANGFUSE_SECRETS.get("SECRET_KEY")
    if not (pk and sk and LANGFUSE_HOST):
        return
    lf = Langfuse(public_key=pk, secret_key=sk, host=LANGFUSE_HOST)
    for rec, row in zip(records, df_rows):
        trace_id = rec.get("trace_id")
        if not trace_id:
            continue
        for metric_name in THRESHOLDS:
            val = row.get(metric_name)
            if val is not None:
                lf.score(trace_id=trace_id, name=f"ragas_{metric_name}", value=float(val))
    lf.flush()

def main() -> int:
    with open("golden_dataset.json", "r", encoding="utf-8") as f:
        golden = json.load(f)

    print(f"Running {len(golden)} golden queries against {AGENT_BASE_URL}...")
    records = asyncio.run(collect_agent_runs(golden))

    eval_ds = Dataset.from_list(
        [
            {
                "user_input": r["user_input"],
                "response": r["response"],
                "retrieved_contexts": r["retrieved_contexts"],
                "reference": r["reference"],
            }
            for r in records
        ]
    )

    judge_llm = ChatOpenAI(
        model=JUDGE_MODEL,
        openai_api_key=GATEWAY_API_KEY,
        openai_api_base=f"{GATEWAY_BASE_URL}/v1",
        temperature=0.0,
    )
    embeddings = OpenAIEmbeddings(
        model=EMBEDDING_MODEL,
        openai_api_key=GATEWAY_API_KEY,
        openai_api_base=f"{GATEWAY_BASE_URL}/v1",
    )

    result = evaluate(
        dataset=eval_ds,
        metrics=[Faithfulness(), AnswerRelevancy(), ContextPrecision()],
        llm=judge_llm,
        embeddings=embeddings,
    )

    df = result.to_pandas()
    push_scores_to_langfuse(records, df.to_dict(orient="records"))

    print("\n=== Ragas Quality Gate Scorecard ===")
    failed = False
    for metric, min_score in THRESHOLDS.items():
        mean_val = float(df[metric].mean())
        status = "PASS" if mean_val >= min_score else "FAIL"
        print(f"  {metric:<20}: {mean_val:.4f} (threshold >= {min_score:.2f}) [{status}]")
        if mean_val < min_score:
            failed = True

    if failed:
        print("\nQuality Gate FAILED: One or more Ragas metrics fell below threshold.")
        return 1

    print("\nQuality Gate PASSED!")
    return 0

if __name__ == "__main__":
    sys.exit(main())
