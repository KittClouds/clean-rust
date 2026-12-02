"""Ephemeral localhost-only synthetic bearer-auth canary server for Stage 5 rehearsal.

Reads one ephemeral synthetic token line from stdin (never passed via argv),
binds 127.0.0.1:0, writes {"host":"127.0.0.1","port":<N>} to --ready-file,
and responds 200 ONLY to matching Authorization: Bearer <token> requests on
/v1/synthetic-protected, returning 401 Unauthorized to all other requests.
"""

from __future__ import annotations

import argparse
import hmac
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import sys


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ready-file", type=Path, required=True)
    args = parser.parse_args()

    token = sys.stdin.readline().strip()
    if len(token) < 16:
        raise ValueError("Synthetic canary token must be at least 16 characters")
    expected_header = f"Bearer {token}"

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self) -> None:
            if self.path != "/v1/synthetic-protected":
                self.send_response(404)
                self.send_header("Content-Type", "application/json")
                self.end_headers()
                self.wfile.write(b'{"error":"not_found"}\n')
                return
            auth = self.headers.get("Authorization", "")
            if hmac.compare_digest(auth, expected_header):
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.end_headers()
                self.wfile.write(b'{"status":"synthetic_authorized_ok"}\n')
            else:
                self.send_response(401)
                self.send_header("Content-Type", "application/json")
                self.end_headers()
                self.wfile.write(b'{"error":"unauthorized"}\n')

        def log_message(self, fmt: str, *args) -> None:
            return

    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    host, port = server.server_address
    payload = json.dumps({"host": host, "port": port}) + "\n"
    with args.ready_file.open("x", encoding="utf-8") as stream:
        stream.write(payload)
    try:
        server.serve_forever(poll_interval=0.2)
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
