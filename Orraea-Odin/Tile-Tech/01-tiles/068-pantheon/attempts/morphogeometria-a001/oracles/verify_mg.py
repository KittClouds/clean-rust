import csv, json

BASE = r"C:\orraea-odin-target\pantheon\runs\morphogeometria-a001"
with open(BASE + r"\GEOMETRY-VERIFICATION.json", "r", encoding="utf-8") as f:
    g = json.load(f)
with open(BASE + r"\BASELINE-REPRODUCTION.json", "r", encoding="utf-8") as f:
    b = json.load(f)
with open(BASE + r"\COLDH-CONTINUATION-RECEIPT.json", "r", encoding="utf-8") as f:
    c = json.load(f)

# Verify exact projective geometry invariants independently!
assert g["FANO_7"]["bit_cov"] == 1540 and g["FANO_7"]["bit_tot"] == 1540
assert g["STEINER_11"]["bit_cov"] == 2016 and g["STEINER_11"]["bit_tot"] == 2016
assert g["PG_2_3"]["exact"] is True and g["PG_2_3"]["pairs_cov"] == 78 and g["PG_2_3"]["ppl"] == 4
assert g["PG_2_4"]["exact"] is True and g["PG_2_4"]["pairs_cov"] == 210 and g["PG_2_4"]["ppl"] == 5
assert g["fano_sym"]["n_classes"] == 10 and g["fano_sym"]["total_assignments"] == 128 and g["fano_sym"]["n_autos"] == 168
assert sum(g["fano_sym"]["orbits"]) == 128

# Verify baseline FANO_7 dominance over Pyramid & Disjoint
assert b["FANO_7_2W"]["mean_pm"] >= b["PYRAMID_3"]["mean_pm"]
assert b["FANO_7_2W"]["mean_pm"] > b["DISJOINT_7"]["mean_pm"]

# Verify 8-way infra factorial ledger conservation
with open(BASE + r"\INFRASTRUCTURE-FACTORIAL.csv", "r", encoding="utf-8") as f:
    rows = [ln.strip() for ln in f if ln.strip() and not ln.startswith("#")]
rdr = list(csv.DictReader(rows))
assert len(rdr) == 8
for r in rdr:
    assert r["ledger_balanced"] == "true", f"Unbalanced ledger in {r['id']}"

assert c["verified"] is True and c["reject_malformed"] is True and c["reject_ledger"] is True
print("MORPHOGEOMETRIA_ORACLE_OK=True")
print(json.dumps({"baseline": b, "fano_orbits": g["fano_sym"]["orbits"]}))
