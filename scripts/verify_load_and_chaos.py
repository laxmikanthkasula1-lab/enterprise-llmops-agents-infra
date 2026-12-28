import asyncio
import json
import os
import statistics
import time
import urllib.request

AGENT_BASE_URL = os.environ["AGENT_BASE_URL"].rstrip("/")

async def send_probe(idx: int) -> tuple[int, float]:
    def _post():
        t0 = time.perf_counter()
        req = urllib.request.Request(
            f"{AGENT_BASE_URL}/v1/agent/invoke",
            data=json.dumps({"query": f"Probe {idx}: How does the enterprise AI platform route requests?", "top_k": 3}).encode(),
            headers={"Content-Type": "application/json"},
            method="POST",
        )
        with urllib.request.urlopen(req, timeout=30) as resp:
            return resp.status, (time.perf_counter() - t0) * 1000
    return await asyncio.to_thread(_post)

async def main():
    total, concurrency = 12, 4
    print(f"=== Concurrent Load Test ({total} requests, concurrency={concurrency}) ===")
    sem = asyncio.Semaphore(concurrency)
    latencies, errors = [], 0

    async def bounded(i: int):
        async with sem:
            return await send_probe(i)

    results = await asyncio.gather(*(bounded(i) for i in range(1, total + 1)), return_exceptions=True)
    for r in results:
        if isinstance(r, Exception):
            errors += 1
        else:
            code, ms = r
            if code == 200:
                latencies.append(ms)
            else:
                errors += 1

    if latencies:
        s = sorted(latencies)
        p50 = statistics.median(s)
        p95 = s[max(0, int(len(s) * 0.95) - 1)]
        p99 = s[-1]
        print(f"  Success: {len(latencies)}/{total} | Errors: {errors}")
        print(f"  Latency -> p50: {p50:.1f} ms | p95: {p95:.1f} ms | p99: {p99:.1f} ms")
    else:
        print(f"  All {total} probes failed (errors={errors}).")

if __name__ == "__main__":
    asyncio.run(main())
