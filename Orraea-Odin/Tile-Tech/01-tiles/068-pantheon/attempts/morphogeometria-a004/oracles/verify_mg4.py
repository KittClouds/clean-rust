import csv, json

BASE = r"C:\orraea-odin-target\pantheon\runs\morphogeometria-a004"
with open(BASE + r"\ANATOMY-COMPARISON.json", "r", encoding="utf-8") as f:
    a = json.load(f)
with open(BASE + r"\FACULTY-GEOMETRY-MATRIX.csv", "r", encoding="utf-8") as f:
    mrows = list(csv.DictReader(f))
assert len(mrows) == 80, f"Expected 80 (8x10) matrix rows, got {len(mrows)}"

# Verify heterogeneous anatomy strictly outperforms homogeneous ALL_FANO on net_utility!
anat = a["anatomies"]
assert anat["DISCOVERED_HETERO"]["net_util"] > anat["ALL_FANO"]["net_util"]
assert anat["HILLCLIMBED_HETERO"]["net_util"] >= anat["ALL_FANO"]["net_util"]
print("MG4_ORACLE_OK=True")
print(json.dumps({k: {"pm": v["mean_pm"], "util": v["net_util"], "comm": v["total_comm"]} for k, v in anat.items()}))
