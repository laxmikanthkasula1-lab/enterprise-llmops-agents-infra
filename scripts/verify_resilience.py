import argparse
import asyncio
import json
import statistics
import time
import httpx

SAMPLE_QUERIES = [
    "How does the AI Gateway handle model fallback and caching?",
    "Explain how pgvector and tsvector are combined in Hybrid RAG.",
    "Where are OpenTelemetry traces and Ragas evaluation scores stored?",
    "What security controls protect the internal VPC endpoints?",
]

async def send_request(client: httpx.AsyncClient, url: str, query: str) -> dict:
    t0 = time.perf_counter()
    try:
        resp = await client.post(url, json={"query": query, "top_k": 5})
        elapsed = round((time.perf_counter() - t0) * 1000, 2)
        return {"status": resp.status_code, "latency_ms": elapsed, "ok": resp.status_code == 200}
    except Exception as exc:
        elapsed = round((time.perf_counter() - t0) * 1000, 2)
        return {"status": 0, "latency_ms": elapsed, "ok": False, "error": str(exc)}

async def run_load_test(base_url: str, concurrency: int, total_requests: int) -> None:
    url = f"{base_url.rstrip('/')}/v1/agent/invoke"
    sem = asyncio.Semaphore(concurrency)

    async with httpx.AsyncClient(timeout=60.0) as client:
        async def worker(idx: int):
            async with sem:
                return await send_request(client, url, SAMPLE_QUERIES[idx % len(SAMPLE_QUERIES)])

        results = await asyncio.gather(*(worker(i) for i in range(total_requests)))

    latencies = sorted(r["latency_ms"] for r in results if r["ok"])
    failures = [r for r in results if not r["ok"]]

    print(f"\n=== Load Verification Summary ({total_requests} reqs, concurrency={concurrency}) ===")
    print(f"  Success Rate : {len(latencies)}/{total_requests} ({(len(latencies)/total_requests)*100:.1f}%)")
    if latencies:
        p95_idx = min(len(latencies) - 1, int(len(latencies) * 0.95))
        print(f"  p50 Latency  : {statistics.median(latencies):.2f} ms")
        print(f"  p95 Latency  : {latencies[p95_idx]:.2f} ms")
        print(f"  Max Latency  : {max(latencies):.2f} ms")
    if failures:
        print(f"  Sample Error : {json.dumps(failures[0])}")

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Verify LangGraph Agent API latency and resilience")
    parser.add_argument("--base-url", required=True, help="Internal Agent ALB base URL")
    parser.add_argument("--concurrency", type=int, default=4)
    parser.add_argument("--requests", type=int, default=12)
    args = parser.parse_args()
    asyncio.run(run_load_test(args.base_url, args.concurrency, args.requests))
