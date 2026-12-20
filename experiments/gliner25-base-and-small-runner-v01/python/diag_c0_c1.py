import json
from pathlib import Path

base = Path(r"C:\code land\clean-rust\experiments\gliner25-base-and-small-runner-v01\receipts\armC_small")
def load(p):
    return {(r["start"], r["end"], r["label"], r["text"]): r for r in (json.loads(l) for l in open(p, encoding="utf-8"))}

c0 = load(base / "C0_small_cpu_fp32.jsonl")
c1 = load(base / "C1_small_cuda_fp32_notf32_iob_b1.jsonl")
print("Only in C0 (CPU):", len(set(c0) - set(c1)))
for k in sorted(set(c0) - set(c1)):
    print("  C0:", c0[k]["chunk_index"], k, round(c0[k]["score"], 5))
print("Only in C1 (CUDA):", len(set(c1) - set(c0)))
for k in sorted(set(c1) - set(c0)):
    print("  C1:", c1[k]["chunk_index"], k, round(c1[k]["score"], 5))
diffs = sorted(
    [(abs(c0[k]["score"] - c1[k]["score"]), k, c0[k]["score"], c1[k]["score"], c0[k]["chunk_index"]) for k in set(c0) & set(c1)],
    reverse=True,
)
print("Top 8 score deltas:")
for d in diffs[:8]:
    print(" ", d)
