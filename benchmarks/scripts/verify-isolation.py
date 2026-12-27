#!/usr/bin/env python3
"""Concurrent request-isolation and exception-leakage verification suite."""

import concurrent.futures
import json
import sys
import urllib.error
import urllib.request
import uuid


EXPECTED_KEYS = {"tenant_id", "nonce", "tag"}
OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}))


def send_probe(base_url: str, idx: int, should_fail: bool) -> tuple[bool, str]:
    tenant = f"tenant-{idx}"
    nonce = f"{idx}-{uuid.uuid4().hex}"
    url = f"{base_url.rstrip('/')}/isolation" + ("?fail=1" if should_fail else "")
    req = urllib.request.Request(
        url,
        headers={
            "X-Tenant-Id": tenant,
            "X-Request-Nonce": nonce,
        },
    )
    try:
        with OPENER.open(req, timeout=5) as resp:
            status = resp.status
            body = json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as e:
        status = e.code
        try:
            body = json.loads(e.read().decode("utf-8"))
        except Exception:
            body = {}
    except Exception as exc:
        return False, f"req={idx} fail={should_fail}: transport error: {exc}"

    if should_fail:
        if status != 500 or body.get("status") != "error":
            return False, f"req={idx} expected 500 error, got status={status} body={body}"
        return True, ""

    if status != 200:
        return False, f"req={idx} expected 200, got status={status} body={body}"
    if body.get("status") != "ok":
        return False, f"req={idx} expected status=='ok', got {body}"
    if body.get("tenant_id") != tenant:
        return False, f"req={idx} tenant leak: expected={tenant!r} got={body.get('tenant_id')!r}"
    if body.get("nonce") != nonce:
        return False, f"req={idx} nonce leak: expected={nonce!r} got={body.get('nonce')!r}"
    keys = set(body.get("keys") or [])
    if keys != EXPECTED_KEYS:
        return False, f"req={idx} key leak: expected={EXPECTED_KEYS} got={keys}"

    return True, ""


def verify_target(name: str, base_url: str, concurrency: int = 100, total_requests: int = 500) -> bool:
    print(f"=== Verifying isolation: {name} ({base_url}) | c={concurrency}, n={total_requests} ===")
    failures: list[str] = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=concurrency) as pool:
        futures = [
            pool.submit(send_probe, base_url, idx, (idx % 5 == 0))
            for idx in range(total_requests)
        ]
        for fut in concurrent.futures.as_completed(futures):
            ok, msg = fut.result()
            if not ok:
                failures.append(msg)

    if failures:
        print(f"  FAIL ({len(failures)}/{total_requests} failed):")
        for msg in failures[:10]:
            print(f"    - {msg}")
        return False

    print(f"  PASS ({total_requests}/{total_requests} isolated, 0 leaks, 100 simulated 500s clean)")
    return True


def main() -> None:
    targets = sys.argv[1:]
    if not targets:
        print("Usage: verify-isolation.py <name=url> [<name=url> ...]", file=sys.stderr)
        print("Example: verify-isolation.py node=http://127.0.0.1:8082 bun=http://127.0.0.1:8083", file=sys.stderr)
        sys.exit(1)

    all_ok = True
    for item in targets:
        if "=" in item:
            name, url = item.split("=", 1)
        else:
            name, url = item, item
        if not verify_target(name, url):
            all_ok = False

    if not all_ok:
        sys.exit(1)
    print("All request-isolation & leak-verification checks passed!")


if __name__ == "__main__":
    main()
