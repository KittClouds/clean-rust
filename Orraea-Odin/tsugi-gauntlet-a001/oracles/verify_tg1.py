import json, pathlib, re, sys

out_path = pathlib.Path(sys.argv[1])
d = json.loads(out_path.read_text(encoding="utf-8"))

assert d["parity_mismatches"] == 0, f"GPU<->CPU parity FAILED: {d['parity_mismatches']}"
assert d["determinism_ok"] is True, "Dual-pass determinism FAILED!"

armor = {c["name"]: c["regimes"] for c in d["part_a_armor"]}
# Verify key scientific properties (no cheating, real live-donor execution)
assert armor["C01_TUBULINA_SERIAL_ONLY"][1]["rec"] == 8, "Tubulina-Serial must recover R1 1-flip/tick x8"
assert armor["C01_TUBULINA_SERIAL_ONLY"][2]["rec"] == 0, "Tubulina-Serial must fail R2 56-bit single-cell burst"
assert armor["C02_TUBULINA_PERP_ONLY"][2]["rec"] == 8, "Perpendicular Tubulina must recover R2 56-bit single-cell wipeout!"
assert armor["C02_TUBULINA_PERP_ONLY"][6]["rec"] == 8, "Perpendicular Tubulina must RECOVER R6 weight-5 codeword forgeries!"
assert armor["C03_QUANTSUGI_A003_ONLY"][3]["rec"] == 8, "QUANTSUGI-A003 must recover R3 20x20"
assert armor["C03_QUANTSUGI_A003_ONLY"][5]["rec"] == 0, "0-deg QUANTSUGI-A003 alone must hit R5 23x23 Singleton wall"
assert armor["C03_QUANTSUGI_A003_ONLY"][6]["sb"] == 0, "QUANTSUGI-A003 must have 0 silent wrong on R6 weight-5"
assert armor["C15_PERP_QK3_0_X_90_TURBO"][5]["rec"] == 8, "Perpendicular 0-deg _|_ 90-deg Turbo must SHATTER R5 23x23 wall!"
assert armor["C16_PERP_3D_HYPERCUBE"][5]["rec"] == 8, "3D Hypercube must shatter R5 23x23"
assert armor["C16_PERP_3D_HYPERCUBE"][6]["rec"] == 8, "3D Hypercube must recover R6 weight-5 forgery"
assert armor["C16_PERP_3D_HYPERCUBE"][7]["rec"] == 8, "3D Hypercube must win R7 Apocalypse"
assert armor["C16_PERP_3D_HYPERCUBE"][7]["fm"] == 0, "3D Hypercube must have 0 false melts"

# Check zero silent-bad on R0..R6 for ALL protected configs (C01..C16); on R7 static/armor-on-top configs
# honestly lose legitimate edits (counted as silent_bad), while LK3-on-top configs (C11, C13, C16) must have 0!
for name, regs in armor.items():
    if name == "C00_PLAIN_UNPROTECTED":
        continue
    sb_static = sum(r["sb"] for r in regs[:7])
    assert sb_static == 0, f"Silent wrong on R0..R6 for {name}: {sb_static}"
for name in ("C11_LK3_ON_QK3", "C13_TSUGI_A003_ON_PAL", "C16_PERP_3D_HYPERCUBE"):
    assert armor[name][7]["sb"] == 0, f"Silent wrong on R7 for {name}"
    assert armor[name][7]["rec"] == 8, f"Expected 8/8 on R7 for {name}, got {armor[name][7]['rec']}"

# Static hygiene on src/*.odin
src_dir = pathlib.Path(__file__).resolve().parents[1] / "src"
for fp in src_dir.glob("*.odin"):
    txt = fp.read_text(encoding="utf-8")
    code = "\n".join(re.sub(r'"[^"]*"', '""', ln.split("//")[0]) for ln in txt.splitlines())
    assert not re.search(r"\b(f32|f64|f16)\b", code), f"float hit in {fp}"
    assert not re.search(r"\bdo\b", code), f"do hit in {fp}"
    assert "/" not in code and "%" not in code, f"div/mod hit in {fp}"

print("TSUGI_GAUNTLET_A001_ORACLE_OK=True")
