"""One Chief-granted public code-cache preparation operation, never collector code."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
import ssl
import sys
import urllib.request

URL = "https://static.crates.io/crates/fiat-crypto/fiat-crypto-0.2.9.crate"
EXPECTED = "28dea519a9695b9977216879a3ebfddf92f1c08c05d984f8996aecd6ecdc811d"
CACHE = Path(r"C:\Users\shuga\.cargo\registry\cache\index.crates.io-1949cf8c6b5b557f\fiat-crypto-0.2.9.crate")
OUTPUT = Path(r"C:\rp02-dependency-fetch-evidence-20261020-v1")
LIMIT = 8 * 1024 * 1024


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *_args, **_kwargs):
        return None


def main() -> int:
    if len(sys.argv) != 1 or OUTPUT.exists() or CACHE.exists():
        print("PREPARATION_SCOPE_REFUSED")
        return 2
    OUTPUT.mkdir(exist_ok=False)
    status = "REFUSED"
    size = 0
    try:
        opener = urllib.request.build_opener(
            urllib.request.ProxyHandler({}), NoRedirect(),
            urllib.request.HTTPSHandler(context=ssl.create_default_context()))
        request = urllib.request.Request(URL, headers={"User-Agent": "Kammi-RP02-code-cache-preparation/1"})
        with opener.open(request, timeout=30) as response:
            if response.status != 200 or response.geturl() != URL:
                raise ValueError("RESPONSE_REFUSED")
            raw = response.read(LIMIT + 1)
        if len(raw) > LIMIT or hashlib.sha256(raw).hexdigest() != EXPECTED:
            raise ValueError("CHECKSUM_REFUSED")
        with (OUTPUT / "download.crate").open("xb") as f:
            f.write(raw)
        with CACHE.open("xb") as f:
            f.write(raw)
        size = len(raw)
        status = "PINNED_PUBLIC_DEPENDENCY_CACHED"
    except BaseException:
        # No arbitrary network, exception, proxy, or environment details in diagnostics.
        print("PINNED_PUBLIC_DEPENDENCY_FETCH_REFUSED")
    finally:
        receipt = {"schema": "RP02_CHIEF_PUBLIC_DEPENDENCY_FETCH_V1", "status": status,
                   "url": URL, "sha256": "sha256:" + EXPECTED, "bytes": size,
                   "cache": str(CACHE), "archive_executed": False,
                   "historical_access": False, "collector_or_consumer_network_authority": False}
        with (OUTPUT / "FETCH-RECEIPT.json").open("xb") as f:
            f.write(json.dumps(receipt, sort_keys=True, separators=(",", ":")).encode())
    if status == "PINNED_PUBLIC_DEPENDENCY_CACHED":
        print(status)
        return 0
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
