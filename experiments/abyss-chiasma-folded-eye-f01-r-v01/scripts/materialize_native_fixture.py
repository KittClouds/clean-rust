import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
for name in ("DEV", "SELECT", "STRESS"):
    src = ROOT / "data" / f"{name}.jsonl"
    dst = ROOT / "data" / f"{name}.tsv"
    with src.open(encoding="utf-8") as source, dst.open("w", encoding="ascii", newline="\n") as out:
        for line in source:
            row = json.loads(line)
            q = ",".join(f"{x:08x}" for x in row["query_bits"])
            x = ",".join(f"{v:08x}" for v in row["item_bits"])
            qe = ",".join(f"{i}:{v:08x}" for i, v in row["query_edits"])
            xe = ",".join(f"{i}:{v:08x}" for i, v in row["item_edits"])
            out.write(f'{name}|{row["case"]}|{row["dimension"]}|{q}|{x}|{qe}|{xe}\n')
    payload = dst.read_bytes()
    print(json.dumps({
        "population": name, "file": f"data/{name}.tsv",
        "bytes": len(payload), "sha256": hashlib.sha256(payload).hexdigest()
    }, sort_keys=True))
