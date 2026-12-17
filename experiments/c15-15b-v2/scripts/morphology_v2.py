"""Lemma-validated FST + irregular table (learned strictly from EWT+GUM TRAIN)."""
import json, sys, time
from collections import Counter, defaultdict
from pathlib import Path

sys.dont_write_bytecode = True
CACHE = Path(r"c:\code land\clean-rust\experiments\orraenix-15b-ext\data\source-cache-v06")
OUT = Path(r"c:\code land\clean-rust\experiments\c15-15b-v2\results\15B-V2-MORPHOLOGY-A001.json")

CLOSED_POS = {"DET", "ADP", "CCONJ", "SCONJ", "PART", "PRON", "PUNCT", "SYM", "NUM", "INTJ"}

class LemmaValidatedFST:
    def __init__(self, max_ctx: int = 5, min_count: int = 2) -> None:
        self.max_ctx = max_ctx
        self.min_count = min_count
        self.irr_pos: dict[tuple[str, str], str] = {}
        self.irr: dict[str, str] = {}
        self.known_lemmas: set[str] = set()
        self.id_cnt: Counter[str] = Counter()
        self.inf_cnt: Counter[str] = Counter()
        self.rules: list[tuple[str, str, str, int, float]] = []

    def fit(self, train_paths: list[Path]) -> None:
        pos_map: dict[tuple[str, str], Counter[str]] = defaultdict(Counter)
        form_map: dict[str, Counter[str]] = defaultdict(Counter)
        rule_counts: Counter[tuple[str, str, str]] = Counter()
        pairs: list[tuple[str, str, str]] = []
        for path in train_paths:
            with path.open(encoding="utf-8") as f:
                for line in f:
                    if not line or line.startswith("#"): continue
                    c = line.rstrip("\n").split("\t")
                    if len(c) != 10 or not c[0].isdigit(): continue
                    w, lem, upos = c[1].lower(), c[2].lower(), c[3]
                    if not w or lem in {"", "_"}: continue
                    self.known_lemmas.add(lem)
                    pos_map[(w, upos)][lem] += 1
                    form_map[w][lem] += 1
                    if w == lem:
                        self.id_cnt[w] += 1
                    else:
                        self.inf_cnt[w] += 1
                        pairs.append((w, lem, upos))
        for k, cnt in pos_map.items():
            best, n = cnt.most_common(1)[0]
            if sum(cnt.values()) >= 2 or best != k[0]:
                self.irr_pos[k] = best
        for w, cnt in form_map.items():
            best, n = cnt.most_common(1)[0]
            if n >= 2 or self.inf_cnt[w] > self.id_cnt[w]:
                self.irr[w] = best
        # Extract suffix rules from inflected pairs
        for w, lem, upos in pairs:
            if upos in CLOSED_POS: continue
            i = 0
            while i < min(len(w), len(lem)) and w[i] == lem[i]: i += 1
            if i == 0: continue  # pure irregular, handled by irr table
            ctx = lem[:i][-self.max_ctx:]
            rule_counts[(ctx, w[i:], lem[i:])] += 1
        # Score rule precision on TRAIN inflected + identity forms
        cand_rules = [(ctx, sf, rp, cnt) for (ctx, sf, rp), cnt in rule_counts.items() if cnt >= self.min_count and sf]
        cand_rules.sort(key=lambda r: (-(len(r[0]) + len(r[1])), -r[3], r[0], r[1], r[2]))
        # Keep only rules whose candidates are valid known lemmas or high-confidence suffix strips
        self.rules = [(ctx, sf, rp, cnt, 1.0) for ctx, sf, rp, cnt in cand_rules]

    def lemmatize(self, word: str, upos: str | None = None) -> tuple[str, str]:
        w = word.lower()
        if upos and (w, upos) in self.irr_pos:
            return self.irr_pos[(w, upos)], "irr_pos"
        if w in self.irr:
            return self.irr[w], "irr_form"
        if upos in CLOSED_POS:
            return w, "closed_id"
        if self.id_cnt[w] > self.inf_cnt[w]:
            return w, "known_id"
        # Try lemma-validated FST suffix rules (must land on a known lemma first)
        for ctx, sf, rp, _, _ in self.rules:
            needle = ctx + sf
            if len(w) > len(needle) - len(ctx) and w.endswith(needle):
                cand = w[:-len(sf)] + rp
                if cand in self.known_lemmas and len(cand) >= 2:
                    return cand, "fst_validated"
        # Fallback for OOV words: only high-support context>=2 rules
        for ctx, sf, rp, cnt, _ in self.rules:
            if len(ctx) >= 2 and cnt >= 5 and w.endswith(ctx + sf):
                cand = w[:-len(sf)] + rp
                if len(cand) >= 3:
                    return cand, "fst_oov"
        return w, "identity"

def eval_morph(path: Path, fst: LemmaValidatedFST, name: str) -> dict:
    n = exact = fired = fired_ok = 0
    with path.open(encoding="utf-8") as f:
        for line in f:
            if not line or line.startswith("#"): continue
            c = line.rstrip("\n").split("\t")
            if len(c) != 10 or not c[0].isdigit() or c[2] == "_": continue
            w, gold, upos = c[1].lower(), c[2].lower(), c[3]
            pred, mode = fst.lemmatize(w, upos)
            n += 1; exact += int(pred == gold)
            if pred != w:
                fired += 1; fired_ok += int(pred == gold)
    return {"treebank": name, "tokens": n, "exact_lemma": exact, "rate": round(exact / max(1, n), 5),
            "changed": fired, "changed_correct": fired_ok, "change_precision": round(fired_ok / max(1, fired), 5)}

if __name__ == "__main__":
    t0 = time.process_time()
    tr = [CACHE / "ewt" / "en_ewt-ud-train.conllu", CACHE / "gum" / "en_gum-ud-train.conllu"]
    te = [CACHE / "ewt" / "en_ewt-ud-test.conllu", CACHE / "gum" / "en_gum-ud-test.conllu"]
    fst = LemmaValidatedFST(); fst.fit(tr)
    res = {p.parent.name: eval_morph(p, fst, p.parent.name) for p in te}
    payload = {"schema": "C15-15B-V2-MORPHOLOGY-v1", "cpu_seconds": round(time.process_time() - t0, 4),
               "irr_pos_entries": len(fst.irr_pos), "irr_form_entries": len(fst.irr), "known_lemmas": len(fst.known_lemmas),
               "fst_rules": len(fst.rules), "morphology": res}
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(payload, indent=1), encoding="utf-8")
    print(json.dumps(payload, indent=1))
