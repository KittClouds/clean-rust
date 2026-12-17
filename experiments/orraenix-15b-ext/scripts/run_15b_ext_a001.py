"""Single bounded 15B-ext developmental run. Refuses overwrite and enforces CPU/RSS caps."""
from __future__ import annotations

import csv
import ctypes
import hashlib
import heapq
import json
import math
import pickle
import random
import re
import statistics
import sys
import time
from collections import Counter, defaultdict
from pathlib import Path

import pyarrow.parquet as pq
sys.path.insert(0, str(Path(__file__).resolve().parent))
import arc_hybrid as ah

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / "data" / "source-cache-v06"
RUN = ROOT / "runs" / "15B-EXT-EVAL-A001"
CPU_CAP = 360.0
FIT_CAP = 175.0
SEED = 1503
ALPHA = 0.05


def sha_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def win_mem() -> tuple[int | None, int | None]:
    try:
        class PMC(ctypes.Structure):
            _fields_ = [("cb", ctypes.c_ulong), ("PageFaultCount", ctypes.c_ulong),
                        ("PeakWorkingSetSize", ctypes.c_size_t), ("WorkingSetSize", ctypes.c_size_t),
                        ("QuotaPeakPagedPoolUsage", ctypes.c_size_t), ("QuotaPagedPoolUsage", ctypes.c_size_t),
                        ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t), ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
                        ("PagefileUsage", ctypes.c_size_t), ("PeakPagefileUsage", ctypes.c_size_t),
                        ("PrivateUsage", ctypes.c_size_t)]
        class MSX(ctypes.Structure):
            _fields_ = [("dwLength", ctypes.c_ulong), ("dwMemoryLoad", ctypes.c_ulong),
                        ("ullTotalPhys", ctypes.c_ulonglong), ("ullAvailPhys", ctypes.c_ulonglong),
                        ("ullTotalPageFile", ctypes.c_ulonglong), ("ullAvailPageFile", ctypes.c_ulonglong),
                        ("ullTotalVirtual", ctypes.c_ulonglong), ("ullAvailVirtual", ctypes.c_ulonglong),
                        ("ullAvailExtendedVirtual", ctypes.c_ulonglong)]
        kernel = ctypes.WinDLL("kernel32", use_last_error=True)
        psapi = ctypes.WinDLL("psapi", use_last_error=True)
        kernel.GetCurrentProcess.restype = ctypes.c_void_p
        psapi.GetProcessMemoryInfo.argtypes = [ctypes.c_void_p, ctypes.POINTER(PMC), ctypes.c_ulong]
        psapi.GetProcessMemoryInfo.restype = ctypes.c_int
        kernel.GlobalMemoryStatusEx.argtypes = [ctypes.c_void_p]
        kernel.GlobalMemoryStatusEx.restype = ctypes.c_int
        pm = PMC(); pm.cb = ctypes.sizeof(PMC)
        proc = kernel.GetCurrentProcess()
        ok = psapi.GetProcessMemoryInfo(proc, ctypes.byref(pm), pm.cb)
        ms = MSX(); ms.dwLength = ctypes.sizeof(MSX)
        ok2 = kernel.GlobalMemoryStatusEx(ctypes.byref(ms))
        return (int(pm.PeakWorkingSetSize) if ok else None, int(ms.ullAvailPhys) if ok2 else None)
    except Exception:
        return None, None


def betacf(a: float, b: float, x: float) -> float:
    qab, qap, qam = a + b, a + 1.0, a - 1.0
    c, d = 1.0, 1.0 - qab * x / qap
    if abs(d) < 1e-300:
        d = 1e-300
    d = 1.0 / d
    h = d
    for m in range(1, 201):
        m2 = 2 * m
        aa = m * (b - m) * x / ((qam + m2) * (a + m2))
        d = 1.0 + aa * d
        if abs(d) < 1e-300: d = 1e-300
        c = 1.0 + aa / c
        if abs(c) < 1e-300: c = 1e-300
        d = 1.0 / d; h *= d * c
        aa = -(a + m) * (qab + m) * x / ((a + m2) * (qap + m2))
        d = 1.0 + aa * d
        if abs(d) < 1e-300: d = 1e-300
        c = 1.0 + aa / c
        if abs(c) < 1e-300: c = 1e-300
        d = 1.0 / d
        delta = d * c
        h *= delta
        if abs(delta - 1.0) < 3e-14:
            break
    return h


def ibeta(a: float, b: float, x: float) -> float:
    if x <= 0.0: return 0.0
    if x >= 1.0: return 1.0
    bt = math.exp(math.lgamma(a + b) - math.lgamma(a) - math.lgamma(b) + a * math.log(x) + b * math.log1p(-x))
    if x < (a + 1.0) / (a + b + 2.0):
        return bt * betacf(a, b, x) / a
    return 1.0 - bt * betacf(b, a, 1.0 - x) / b


def beta_ppf(q: float, a: float, b: float) -> float:
    lo, hi = 0.0, 1.0
    for _ in range(70):
        mid = (lo + hi) / 2
        if ibeta(a, b, mid) < q: lo = mid
        else: hi = mid
    return (lo + hi) / 2


def cp(success: int, n: int) -> list[float] | None:
    if n == 0: return None
    lo = 0.0 if success == 0 else beta_ppf(ALPHA / 2, success, n - success + 1)
    hi = 1.0 if success == n else beta_ppf(1 - ALPHA / 2, success + 1, n - success)
    return [lo, hi]


def score_pair(success: int, n: int) -> dict[str, object]:
    return {"successes": success, "n": n, "rate": success / n if n else None,
            "clopper_pearson_95": cp(success, n),
            "zero_failure_3_over_n": (3 / n if n and success == n else None)}


def read_number_pairs(paths: list[Path]) -> tuple[dict[str, set[str]], dict[str, Counter[str]], dict[str, set[str]]]:
    num: dict[str, set[str]] = defaultdict(set)
    pos: dict[str, Counter[str]] = defaultdict(Counter)
    lemma_form: dict[str, set[str]] = defaultdict(set)
    for path in paths:
        with path.open(encoding="utf-8") as f:
            for line in f:
                if not line or line.startswith("#"): continue
                c = line.rstrip("\n").split("\t")
                if len(c) != 10 or not c[0].isdigit(): continue
                form, lemma, upos, feats = c[1].lower(), c[2].lower(), c[3], c[5]
                pos[form][upos] += 1
                if upos in {"NOUN", "PROPN", "PRON"}:
                    for x in feats.split("|"):
                        if x.startswith("Number="):
                            num[form].add(x.split("=", 1)[1])
                if lemma and lemma != "_":
                    lemma_form[form].add(lemma)
    return num, pos, lemma_form


class SuffixFST:
    def __init__(self, max_context: int = 6, minimum: int = 2) -> None:
        self.max_context, self.minimum = max_context, minimum
        self.counts: Counter[tuple[str, str, str]] = Counter()
        self.rules: list[tuple[str, str, str, int]] = []

    def fit(self, train_paths: list[Path]) -> None:
        for path in train_paths:
            with path.open(encoding="utf-8") as f:
                for line in f:
                    if not line or line.startswith("#"): continue
                    c = line.rstrip("\n").split("\t")
                    if len(c) != 10 or not c[0].isdigit(): continue
                    form, lemma = c[1].lower(), c[2].lower()
                    if not form or lemma in {"", "_"} or form == lemma: continue
                    i = 0
                    while i < min(len(form), len(lemma)) and form[i] == lemma[i]: i += 1
                    context = lemma[:i][-self.max_context:]
                    self.counts[(context, form[i:], lemma[i:])] += 1
        self.rules = [(c, fs, ls, count) for (c, fs, ls), count in self.counts.items() if count >= self.minimum]
        self.rules.sort(key=lambda r: (-(len(r[0]) + len(r[1])), -r[3], r[0], r[1], r[2]))

    def apply(self, word: str) -> tuple[str, bool]:
        w = word.lower()
        for context, suffix, repl, _ in self.rules:
            needle = context + suffix
            if len(w) >= len(needle) and w.endswith(needle):
                return w[:-len(suffix)] + repl if suffix else w + repl, True
        return w, False


def norm(text: str) -> str:
    return " ".join(re.findall(r"[\w]+(?:['’][\w]+)?", text.casefold(), re.UNICODE))


def norm_morph(text: str, fst: SuffixFST) -> str:
    return " ".join(fst.apply(x)[0] for x in re.findall(r"[\w]+(?:['’][\w]+)?", text.casefold(), re.UNICODE))


def morphology_eval(path: Path, fst: SuffixFST, treebank: str) -> dict[str, object]:
    n = exact = changed = changed_correct = unseen = 0
    with path.open(encoding="utf-8") as f:
        for line in f:
            if not line or line.startswith("#"): continue
            c = line.rstrip("\n").split("\t")
            if len(c) != 10 or not c[0].isdigit() or c[2] == "_": continue
            word, gold = c[1].lower(), c[2].lower()
            pred, rule = fst.apply(word)
            n += 1; exact += int(pred == gold)
            changed += int(rule)
            changed_correct += int(rule and pred == gold)
            unseen += int(not rule and word != gold)
    return {"treebank": treebank, "tokens": n, "exact_lemma": score_pair(exact, n),
            "rule_fired": changed, "rule_fired_correct": changed_correct,
            "rule_precision": changed_correct / changed if changed else None,
            "fallback_unseen_or_unchanged_wrong": unseen, "rules": len(fst.rules)}


def simple_nli_identity(rows: list[dict[str, str]], fst: SuffixFST, premise_cols: list[str], hyp_col: str, label_col: str) -> dict[str, object]:
    n = pred_n = correct = 0
    gold_count: Counter[str] = Counter()
    for row in rows:
        gold = str(row.get(label_col, "")).strip().lower()
        gold_count[gold] += 1
        n += 1
        h = norm_morph(row.get(hyp_col, ""), fst)
        premises = [norm_morph(row.get(c, ""), fst) for c in premise_cols if row.get(c, "").strip()]
        if h and h in premises:
            pred_n += 1
            correct += int(gold in {"0", "entailment", "yes", "true"})
    return {"items": n, "identity_predictions": pred_n, "coverage": score_pair(pred_n, n),
            "correct_identity_predictions": correct,
            "accuracy_given_prediction": score_pair(correct, pred_n), "source_label_counts": dict(gold_count)}


def wsc_number_eval(path: Path, number_map: dict[str, set[str]]) -> dict[str, object]:
    table = pq.read_table(path).to_pylist()
    decided = correct = 0
    for row in table:
        pnum = number_map.get(str(row["pronoun"]).lower(), set())
        opts = row["options"]
        compatible = []
        for opt in opts:
            toks = re.findall(r"[\w]+(?:['’][\w]+)?", str(opt).lower())
            nset = number_map.get(toks[-1], set()) if toks else set()
            compatible.append(bool(pnum and nset and pnum.intersection(nset)))
        pred = None
        if len(compatible) == 2 and compatible.count(True) == 1:
            pred = compatible.index(True)
        if pred is not None:
            decided += 1; correct += int(pred == int(row["label"]))
    return {"items": len(table), "decided": decided, "correct": correct,
            "coverage": score_pair(decided, len(table)), "accuracy_given_decision": score_pair(correct, decided),
            "abstentions": len(table) - decided,
            "limitation": "number agreement only; syntax, gender and world knowledge not used"}


def raw_parse_coverage(texts: list[str], parser: ah.ArcHybrid, pos_counts: dict[str, Counter[str]], deadline: float) -> dict[str, object]:
    complete = 0; margins: list[float] = []; lengths = Counter()
    for text in texts:
        s = ah.raw_sentence(text, pos_counts)
        lengths[len(s.forms) - 1] += 1
        out = parser.parse(s)
        complete += int(out["complete"])
        if out["margin"] is not None: margins.append(float(out["margin"]))
        if time.process_time() > deadline: raise TimeoutError("CPU cap guard during raw benchmark coverage")
    return {"items": len(texts), "complete": score_pair(complete, len(texts)),
            "mean_best_second_complete_margin": statistics.mean(margins) if margins else None,
            "margin_items": len(margins), "token_length_buckets": dict(Counter(
                "1-10" if n <= 10 else "11-20" if n <= 20 else "21-40" if n <= 40 else "41+" for n in lengths.elements()))}


def cage_match() -> dict[str, object]:
    rng = random.Random(1505)
    out: dict[str, object] = {"seed": 1505, "trials_per_regime": 10000, "scope": "algorithmic schedule equality only"}
    for name, depth_max in (("A1_punctuated_lifo", 16), ("A2_zero_relativizer_lifo", 24)):
        equal_trials = ops_stack = ops_ring = events_total = 0
        for _ in range(10000):
            depth = rng.randint(1, depth_max)
            opens = [rng.getrandbits(32) for _ in range(depth)]
            stack: list[int] = []; stack_out: list[int] = []
            events: list[tuple[int, str, int]] = []
            tick = 0
            for ident in opens:
                tick += 1; events.append((tick, "open", ident))
            for ident in reversed(opens):
                tick += 1; events.append((tick, "close", ident))
            # Explicit stack returns close IDs from the current LIFO state.
            for t, kind, ident in events:
                ops_stack += 1
                if kind == "open": stack.append(ident)
                elif stack and stack[-1] == ident:
                    stack_out.append(stack.pop())
                else:
                    break
            # Delay ring schedules each open event to its matching close time.
            close_time = {ident: depth + 1 + (depth - 1 - i) for i, ident in enumerate(opens)}
            ring: dict[int, list[int]] = defaultdict(list)
            for i, ident in enumerate(opens, start=1):
                ring[close_time[ident] % 64].append(ident); ops_ring += 1
            ring_out: list[int] = []
            for t, kind, ident in events:
                if kind == "close":
                    slot = ring[t % 64]
                    if ident in slot:
                        slot.remove(ident); ring_out.append(ident); ops_ring += 1
                    else:
                        break
            events_total += 2 * depth
            equal_trials += int(stack_out == list(reversed(opens)) and ring_out == list(reversed(opens)) and not stack)
        out[name] = {"stack_push_pop_events": ops_stack, "ring_event_operations": ops_ring,
                     "lifo_events": events_total, "ring_matches_stack": score_pair(equal_trials, 10000),
                     "note": "The ring receives explicit open/close event IDs; this compares schedulers, not language boundary discovery."}
    # Crossing multi-rate deadlines: ring and heap must emit identical (deadline,payload) sets.
    trials = events = equal_trials = ring_ops = heap_ops = 0
    for _ in range(10000):
        now = 0; deadline_events: list[tuple[int, int]] = []
        for ident in range(rng.randint(8, 32)):
            now += rng.randint(0, 2)
            deadline_events.append((now + rng.randint(1, 63), ident))
        max_due = max(d for d, _ in deadline_events)
        size = 64
        ring: list[list[tuple[int, int]]] = [[] for _ in range(size)]
        heap: list[tuple[int, int]] = []
        for due, ident in deadline_events:
            ring[due % size].append((due, ident)); ring_ops += 1
            heapq.heappush(heap, (due, ident)); heap_ops += 1
        r_out: list[tuple[int, int]] = []; h_out: list[tuple[int, int]] = []
        for tick in range(max_due + 1):
            slot = ring[tick % size]
            remain = []
            for due, ident in slot:
                ring_ops += 1
                if due == tick: r_out.append((due, ident))
                else: remain.append((due, ident))
            ring[tick % size] = remain
            while heap and heap[0][0] == tick:
                h_out.append(heapq.heappop(heap)); heap_ops += 1
        trials += 1; events += len(deadline_events); equal_trials += int(sorted(r_out) == sorted(h_out))
    out["B_crossing_multirate"] = {"trials": trials, "events": events,
                                     "ring_vs_heap_exact_trials": score_pair(equal_trials, trials),
                                     "ring_operations": ring_ops, "heap_push_pop_operations": heap_ops,
                                     "note": "Bounded deadlines below ring size; no wrap collision stress beyond the declared max-delay horizon."}
    return out


def write_json(path: Path, obj: object) -> None:
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(obj, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    tmp.replace(path)


def main() -> None:
    if RUN.exists():
        raise SystemExit(f"Refusing to overwrite existing attempt: {RUN}")
    RUN.mkdir(parents=True)
    start_cpu = time.process_time(); start_wall = time.perf_counter(); deadline = start_cpu + 350.0
    peak_ws, free_ram = win_mem()
    if free_ram is not None and free_ram < 4 * 1024**3:
        raise SystemExit(f"Host free RAM below 4 GiB: {free_ram}")
    contract = ROOT / "15B-EXT-EXECUTION-CONTRACT-V01.json"
    src_manifest = ROOT / "results" / "15B-EXT-SOURCE-MANIFEST-V06.json"
    if not src_manifest.exists(): raise SystemExit("Missing source manifest v06")
    output: dict[str, object] = {"schema_version": "15B-EXT-RESULTS-v1", "attempt": "15B-ext-eval-a001",
                                 "status": "running", "contract_sha256": sha_file(contract),
                                 "source_manifest_sha256": sha_file(src_manifest), "cpu_cap_seconds": CPU_CAP,
                                 "fit_budget_seconds": FIT_CAP, "start_peak_working_set_bytes": peak_ws,
                                 "start_available_ram_bytes": free_ram, "stages": {}}
    write_json(RUN / "15B-EXT-RESULTS-A001.json", output)

    train_paths = [CACHE / "ewt" / "en_ewt-ud-train.conllu", CACHE / "gum" / "en_gum-ud-train.conllu"]
    dev_paths = [CACHE / "ewt" / "en_ewt-ud-dev.conllu", CACHE / "gum" / "en_gum-ud-dev.conllu"]
    test_paths = [CACHE / "ewt" / "en_ewt-ud-test.conllu", CACHE / "gum" / "en_gum-ud-test.conllu"]
    load_begin = time.process_time()
    train = [s for p in train_paths for s in ah.read_conllu(p)]
    devs = {p.parent.name: ah.read_conllu(p) for p in dev_paths}
    tests = {p.parent.name: ah.read_conllu(p) for p in test_paths}
    parser = ah.ArcHybrid(beam=8)
    number_map, pos_counts, lemma_forms = read_number_pairs(train_paths)
    parser.pos_counts = pos_counts
    output["dataset_census"] = {"train_sentences": len(train),
                                "projective_train_sentences": sum(ah.is_projective(s) for s in train),
                                "dev_sentences": {k: len(v) for k, v in devs.items()},
                                "test_sentences": {k: len(v) for k, v in tests.items()},
                                "load_cpu_seconds": time.process_time() - load_begin}
    write_json(RUN / "15B-EXT-RESULTS-A001.json", output)

    fit_start = time.process_time()
    try:
        fit = parser.train(train, epochs=1, deadline=min(start_cpu + FIT_CAP, deadline))
        output["stages"]["fit"] = {"status": "complete", **fit, "cpu_seconds": time.process_time() - fit_start}
    except TimeoutError as e:
        output["stages"]["fit"] = {"status": "partial_cpu_cap", "error": str(e), "cpu_seconds": time.process_time() - fit_start}
        output["status"] = "partial_fit_cpu_cap"
        write_json(RUN / "15B-EXT-RESULTS-A001.json", output)
        return
    peak_ws, free_ram = win_mem()
    output["model_parameters"] = {"transition": len(parser.trans.w), "relation": len(parser.rel.w),
                                  "total": len(parser.trans.w) + len(parser.rel.w),
                                  "peak_working_set_bytes": peak_ws, "available_ram_bytes": free_ram}
    with (RUN / "ARC-HYBRID-A001.pkl").open("wb") as f:
        pickle.dump(parser, f, protocol=pickle.HIGHEST_PROTOCOL)
    write_json(RUN / "15B-EXT-RESULTS-A001.json", output)

    # Held-out treebank diagnostic. Gold tokenization and UPOS are intentionally supplied.
    try:
        for split, populations in (("dev", devs), ("test", tests)):
            for treebank, sents in populations.items():
                result = parser.evaluate(sents, deadline=deadline)
                output["stages"].setdefault("ud_" + split, {})[treebank] = result
                write_json(RUN / "15B-EXT-RESULTS-A001.json", output)
    except TimeoutError as e:
        output["status"] = "partial_ud_cpu_cap"
        output["stages"]["cpu_cap_stop"] = str(e)
        write_json(RUN / "15B-EXT-RESULTS-A001.json", output)
        return

    # Train-only suffix transducer; held-out lemma pairs are used for scoring only.
    try:
        fst = SuffixFST()
        fst.fit(train_paths)
        output["stages"]["morphology"] = {p.parent.name: morphology_eval(p, fst, p.parent.name)
                                           for p in test_paths}
        write_json(RUN / "15B-EXT-RESULTS-A001.json", output)
    except Exception as e:
        output["stages"]["morphology"] = {"status": "failed", "error": repr(e)}

    # Exact/morph-normalized identity only. Other relations abstain.
    try:
        med_path = CACHE / "med" / "MED.tsv"
        med_rows = list(csv.DictReader(med_path.read_text(encoding="utf-8-sig").splitlines(), delimiter="\t"))
        med_result = simple_nli_identity(med_rows, fst, ["sentence1"], "sentence2", "gold_label")
        med_result["by_genre"] = {}
        for genre in sorted({x.get("genre", "") for x in med_rows}):
            part = [x for x in med_rows if x.get("genre", "") == genre]
            med_result["by_genre"][genre] = simple_nli_identity(part, fst, ["sentence1"], "sentence2", "gold_label")
        output["stages"]["MED"] = med_result
        fr_path = CACHE / "fracas" / "fracas_in_english_and_french.tsv"
        fr = list(csv.DictReader(fr_path.read_text(encoding="utf-8-sig").splitlines(), delimiter="\t"))
        prem_cols = [f"premise{i}_original" for i in range(1, 6)]
        output["stages"]["FraCaS"] = simple_nli_identity(fr, fst, prem_cols, "hypothesis_original", "label")
        write_json(RUN / "15B-EXT-RESULTS-A001.json", output)
    except Exception as e:
        output["stages"]["NLI_identity"] = {"status": "failed", "error": repr(e)}

    try:
        output["stages"]["WSC273_number_sieve"] = wsc_number_eval(CACHE / "wsc273" / "test-00000-of-00001.parquet", number_map)
        write_json(RUN / "15B-EXT-RESULTS-A001.json", output)
    except Exception as e:
        output["stages"]["WSC273_number_sieve"] = {"status": "failed", "error": repr(e)}

    # External raw-text parser behavior is structural coverage only, never official LM accuracy.
    try:
        sg_dir = CACHE / "syntaxgym" / "test_suites" / "csv"
        sg_results = {}
        for path in sorted(sg_dir.glob("*.csv")):
            groups: dict[tuple[str, str], list[tuple[int, str]]] = defaultdict(list)
            with path.open(encoding="utf-8") as f:
                for r in csv.DictReader(f):
                    groups[(r["item_number"], r["condition_name"])].append((int(r["region_number"]), r["content"]))
            texts = [" ".join(t for _, t in sorted(rows) if t).strip() for rows in groups.values()]
            sg_results[path.stem] = raw_parse_coverage(texts, parser, pos_counts, deadline)
            output["stages"]["SyntaxGym_parse_coverage"] = sg_results
            write_json(RUN / "15B-EXT-RESULTS-A001.json", output)
        marvin_path = CACHE / "marvin" / "data" / "templates" / "all_test_sents.txt"
        mtexts = []
        for line in marvin_path.read_text(encoding="utf-8").splitlines():
            toks = [x.strip() for x in line.split("/s") if x.strip() and x.strip() not in {"<eos>", "</s>"}]
            if toks: mtexts.append(" ".join(toks))
        output["stages"]["MarvinLinzen_parse_coverage"] = raw_parse_coverage(mtexts, parser, pos_counts, deadline)
        output["stages"]["external_parse_metric_status"] = "coverage/margins only; no official LM surprisal claim"
    except TimeoutError as e:
        output["stages"]["external_parse_metric_status"] = "partial_cpu_cap"
        output["stages"]["external_parse_cpu_cap_stop"] = str(e)
    except Exception as e:
        output["stages"]["external_parse_metric_status"] = {"status": "failed", "error": repr(e)}

    try:
        output["stages"]["LIFO_vs_polychrony"] = cage_match()
    except Exception as e:
        output["stages"]["LIFO_vs_polychrony"] = {"status": "failed", "error": repr(e)}
    output["stages"]["Luz_10_seam"] = {"status": "unavailable", "reason": "not transferred locally; no narrative substitute used"}
    output["status"] = "completed" if time.process_time() - start_cpu < CPU_CAP else "partial_cpu_cap"
    output["resource"] = {"process_cpu_seconds": time.process_time() - start_cpu,
                          "wall_seconds": time.perf_counter() - start_wall,
                          "peak_working_set_bytes": win_mem()[0], "available_ram_bytes_at_end": win_mem()[1],
                          "cpu_cap_respected": time.process_time() - start_cpu <= CPU_CAP}
    write_json(RUN / "15B-EXT-RESULTS-A001.json", output)
    print(json.dumps({"status": output["status"], "cpu_seconds": output["resource"]["process_cpu_seconds"],
                      "stages": list(output["stages"]), "result": (RUN / "15B-EXT-RESULTS-A001.json").as_posix()}, indent=2))


if __name__ == "__main__":
    main()
