"""Update t00_population_and_custody_inventory.json with BGE 384D export and Kammi Research Graph assets."""
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ARTIFACTS = ROOT / "artifacts"
DATA = ROOT / "data"
GF1_DATA = ROOT.parent / "orbital-greenfield-01" / "data"
GF2_DATA = ROOT.parent / "orbital-greenfield-02" / "data"
FUS_DATA = ROOT.parent / "orbital-fusion-01" / "data"


def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        while True:
            b = f.read(1 << 20)
            if not b:
                break
            h.update(b)
    return h.hexdigest()


def main():
    inv_p = ARTIFACTS / "t00_population_and_custody_inventory.json"
    inv = json.loads(inv_p.read_text(encoding="utf-8"))

    bge_meta = json.loads((DATA / "h0_scale_bge_small_q.meta.json").read_text(encoding="utf-8"))
    k_corpus = json.loads((DATA / "kammi_research_graph_corpus.json").read_text(encoding="utf-8"))
    k_receipt = json.loads((ARTIFACTS / "kammi_embed_receipt.json").read_text(encoding="utf-8"))

    inv["exported_bge_small_q"] = {
        "n_spans": bge_meta["n_spans"],
        "n_queries": bge_meta["n_queries"],
        "dim": bge_meta["dim"],
        "edge_kind_counts": bge_meta["edge_kind_counts"],
        "spans_bin_sha256": sha256_file(DATA / "h0_scale_bge_small_q.spans.f32.bin"),
    }
    inv["kammi_research_graph"] = {
        "n_nodes": len(k_corpus["items"]),
        "n_edges": len(k_corpus["edges"]),
        "kind_counts": k_corpus["kind_counts"],
        "edge_kind_counts": k_corpus["edge_kind_counts"],
        "embed_receipt": k_receipt,
    }
    inv["inherited_orbital_corpora"] = {
        "observatory_gf1_items": len(json.loads((GF1_DATA / "observatory_corpus.json").read_text(encoding="utf-8"))["items"]),
        "factorial_gf2_items": len(json.loads((GF2_DATA / "factorial_corpus.json").read_text(encoding="utf-8"))["items"]),
        "fresh_holdout_fus1_items": len(json.loads((FUS_DATA / "fresh_holdout_corpus.json").read_text(encoding="utf-8"))["items"]),
    }
    inv_p.write_text(json.dumps(inv, indent=2), encoding="utf-8")
    print("Updated t00 inventory successfully.")


if __name__ == "__main__":
    main()
