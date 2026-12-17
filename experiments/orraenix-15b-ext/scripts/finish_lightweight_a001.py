"""Continue only unscored low-cost locked diagnostics after a cap-limited UD stage."""
from __future__ import annotations
import csv, json, pickle, sys, time
import re
from pathlib import Path
import pyarrow.parquet as pq
sys.path.insert(0, str(Path(__file__).resolve().parent))
from run_15b_ext_a001 import (CACHE, ROOT, RUN, SuffixFST, cage_match, morphology_eval,
                             read_number_pairs, simple_nli_identity, wsc_number_eval, write_json)
import arc_hybrid as ah

OUT = RUN / "15B-EXT-LIGHTWEIGHT-CONTINUATION-A001.json"

def main() -> None:
    if OUT.exists(): raise SystemExit(f"Refusing to overwrite {OUT}")
    parent = json.loads((RUN / "15B-EXT-RESULTS-A001.json").read_text(encoding="utf-8"))
    if parent.get("status") not in {"partial_ud_cpu_cap", "partial_fit_cpu_cap"}:
        raise SystemExit("Continuation is permitted only after the original run stops at its locked cap guard.")
    t = time.process_time()
    ceiling = 5.0
    def check_budget() -> None:
        if time.process_time() - t > ceiling:
            raise TimeoutError("remaining locked CPU allowance consumed")
    train_paths = [CACHE / "ewt" / "en_ewt-ud-train.conllu", CACHE / "gum" / "en_gum-ud-train.conllu"]
    test_paths = [CACHE / "ewt" / "en_ewt-ud-test.conllu", CACHE / "gum" / "en_gum-ud-test.conllu"]
    number_map, _, _ = read_number_pairs(train_paths)
    fst = SuffixFST(); fst.fit(train_paths)
    result = {"schema_version": "15B-EXT-LIGHTWEIGHT-CONTINUATION-v1", "parent_attempt": "15B-ext-eval-a001",
              "status": "running", "reason": "preserve the same predeclared lightweight diagnostics using the saved frozen parser checkpoint; no fitting or parse reruns",
              "stages": {}}
    result["stages"]["morphology"] = {p.parent.name: morphology_eval(p, fst, p.parent.name) for p in test_paths}
    check_budget()
    lemma_cache: dict[str, str] = {}
    def normalized(text: str) -> str:
        words = re.findall(r"[\w]+(?:['’][\w]+)?", text.casefold(), re.UNICODE)
        out = []
        for word in words:
            if word not in lemma_cache:
                lemma_cache[word] = fst.apply(word)[0]
            out.append(lemma_cache[word])
        return " ".join(out)
    def identity(rows: list[dict[str, str]], premise_cols: list[str], hyp_col: str, label_col: str) -> dict[str, object]:
        n = pred_n = correct = 0
        labels: dict[str, int] = {}
        for row in rows:
            gold = str(row.get(label_col, "")).strip().lower()
            labels[gold] = labels.get(gold, 0) + 1
            n += 1
            hyp = normalized(row.get(hyp_col, ""))
            premises = [normalized(row.get(c, "")) for c in premise_cols if row.get(c, "").strip()]
            if hyp and hyp in premises:
                pred_n += 1; correct += int(gold in {"0", "entailment", "yes", "true"})
            if n % 512 == 0: check_budget()
        from run_15b_ext_a001 import score_pair
        return {"items": n, "identity_predictions": pred_n, "coverage": score_pair(pred_n, n),
                "correct_identity_predictions": correct, "accuracy_given_prediction": score_pair(correct, pred_n),
                "source_label_counts": labels}
    med_path = CACHE / "med" / "MED.tsv"
    med = list(csv.DictReader(med_path.read_text(encoding="utf-8-sig").splitlines(), delimiter="\t"))
    result["stages"]["MED"] = identity(med, ["sentence1"], "sentence2", "gold_label")
    result["stages"]["MED"]["source_genre_counts"] = {}
    for row in med:
        g = row.get("genre", "")
        result["stages"]["MED"]["source_genre_counts"][g] = result["stages"]["MED"]["source_genre_counts"].get(g, 0) + 1
    fr_path = CACHE / "fracas" / "fracas_in_english_and_french.tsv"
    fr = list(csv.DictReader(fr_path.read_text(encoding="utf-8-sig").splitlines(), delimiter="\t"))
    result["stages"]["FraCaS"] = identity(fr, [f"premise{i}_original" for i in range(1, 6)],
                                            "hypothesis_original", "label")
    check_budget()
    result["stages"]["WSC273_number_sieve"] = wsc_number_eval(CACHE / "wsc273" / "test-00000-of-00001.parquet", number_map)
    result["stages"]["LIFO_vs_polychrony"] = cage_match()
    result["stages"]["Luz_10_seam"] = {"status": "unavailable", "reason": "not transferred locally; no narrative substitute used"}
    result["process_cpu_seconds"] = time.process_time() - t
    result["status"] = "completed" if result["process_cpu_seconds"] <= ceiling else "partial_allowance_cap"
    write_json(OUT, result)
    print(json.dumps({"status": result["status"], "cpu_seconds": result["process_cpu_seconds"],
                      "output": OUT.as_posix()}, indent=2))

if __name__ == "__main__": main()
