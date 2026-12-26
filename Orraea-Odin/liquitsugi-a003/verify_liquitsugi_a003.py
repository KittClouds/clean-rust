import json, pathlib, sys, re, hashlib

r1 = pathlib.Path(sys.argv[1])
r2 = pathlib.Path(sys.argv[2])
j1 = pathlib.Path(sys.argv[3])
j2 = pathlib.Path(sys.argv[4])

d1 = json.loads(r1.read_text(encoding="utf-8"))
d2 = json.loads(r2.read_text(encoding="utf-8"))
c1 = dict(d1); c1.pop("l3_timing_us", None)
c2 = dict(d2); c2.pop("l3_timing_us", None)
assert c1 == c2, "Dual-pass JSON determinism FAILED!"
assert hashlib.sha256(j1.read_bytes()).hexdigest() == hashlib.sha256(j2.read_bytes()).hexdigest(), "Dual-pass LKJ3 binary determinism FAILED!"

s = d1["l3_summary"]
assert s["hot_bytes"] < 52000, f"Hot canvas too large: {s['hot_bytes']}"
assert s["a3_tot_false"] == 0, f"Expected 0 false local melts across 0-25%, got {s['a3_tot_false']}"
assert s["a3_tot_welded"] == 24, f"Expected 24/24 real edits welded across 0-25%, got {s['a3_tot_welded']}"
assert s["wakes_ok"] and s["cold_restore_ok"] and all(s["cold_wakes_abc"])
assert s["ser_ok"] and s["des_ok"] and s["tamper_sha256_rejected"]
assert s["ram_12x12_heal_ok"] and s["weight5_ram_forgery_caught"]
assert s["ring_300_ok"] and s["ring_compactions"] > 0

src_dir = pathlib.Path(__file__).resolve().parent / "src"
for fp in src_dir.glob("*.odin"):
    txt = fp.read_text(encoding="utf-8")
    code_lines = [re.sub(r'"[^"]*"', '""', ln.split("//")[0]) for ln in txt.splitlines()]
    code = "\n".join(code_lines)
    assert not re.search(r"\b(f32|f64|f16)\b", code), f"float hit in {fp}"
    assert not re.search(r"\bdo\b", code), f"do hit in {fp}"
    if fp.name != "lk3_test.odin":
        assert "/" not in code and "%" not in code, f"div/mod hit in {fp}"

print("LIQUITSUGI_A003_ORACLE_OK=True")
