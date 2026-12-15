"""Recover the LE05 result file registered in a002. A rerun overwrote it; only its timing field differs.
Search that one value until the SHA-256 matches the registered one."""
import hashlib, re
from pathlib import Path

camp = Path(__file__).resolve().parents[1]
p = camp / "results/corrected-expedition/LE05-INHABITED-EYE-V01.json"
WANT, SIZE = "3ebfedbde593", 9153  # registered prefix and size, record a002
now = p.read_bytes()
if hashlib.sha256(now).hexdigest().startswith(WANT):
    raise SystemExit("already the registered file")
m = re.search(rb'"load_and_verify_ns": (\d+)', now)
digits = len(m.group(1)) + SIZE - len(now)
head, tail = now[:m.start(1)], now[m.end(1):]
base = hashlib.sha256(head)
for v in range(10 ** (digits - 1), 10 ** digits, 100):  # Windows timer steps of 100 ns
    h = base.copy()
    h.update(str(v).encode() + tail)
    if h.hexdigest().startswith(WANT):
        keep = camp / "results/reruns"
        keep.mkdir(exist_ok=True)
        (keep / "LE05-INHABITED-EYE-V01.rerun-2026-12-14.json").write_bytes(now)
        p.write_bytes(head + str(v).encode() + tail)
        print("restored; load_and_verify_ns =", v, h.hexdigest())
        break
else:
    raise SystemExit("not found")
