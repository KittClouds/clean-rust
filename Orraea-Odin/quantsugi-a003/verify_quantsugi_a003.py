import json, pathlib, sys, re

r1 = pathlib.Path(sys.argv[1])
r2 = pathlib.Path(sys.argv[2])
d1 = json.loads(r1.read_text(encoding="utf-8"))
d2 = json.loads(r2.read_text(encoding="utf-8"))

# Strip volatile timing before determinism check
c1 = dict(d1); c1.pop("a3_timing_ms", None)
c2 = dict(d2); c2.pop("a3_timing_ms", None)
assert c1 == c2, "Dual-pass determinism FAILED!"

s = d1["a3_summary"]
assert s["sub_8_20"] == 432, f"Expected 432/432 on 8..20, got {s['sub_8_20']}"
assert s["forgeries_caught"] == 32, f"Expected 32/32 weight-5 forgeries caught, got {s['forgeries_caught']}"
assert s["id_pairs_ok"] == 4200, f"Expected 4200/4200 id pairs, got {s['id_pairs_ok']}"
assert s["a3_early_exits"] > 0, "Expected MDS early exits > 0"
assert s["p21_full"] >= s["p21_a2_full"], f"21x21 regressed: {s['p21_full']} vs {s['p21_a2_full']}"

# Static hygiene scan on src/*.odin
src_dir = pathlib.Path(__file__).resolve().parent / "src"
for fp in src_dir.glob("*.odin"):
    txt = fp.read_text(encoding="utf-8")
    code_lines = [re.sub(r'"[^"]*"', '""', ln.split("//")[0]) for ln in txt.splitlines()]
    code = "\n".join(code_lines)
    assert not re.search(r"\b(f32|f64|f16)\b", code), f"float hit in {fp}"
    assert not re.search(r"\bdo\b", code), f"do hit in {fp}"
    if fp.name != "qk3_test.odin":
        assert "/" not in code and "%" not in code, f"div/mod hit in {fp}"

print("QUANTSUGI_A003_ORACLE_OK=True")
