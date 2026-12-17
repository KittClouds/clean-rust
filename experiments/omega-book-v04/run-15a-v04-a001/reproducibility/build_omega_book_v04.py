"""Omega Book v04 (15A-v04-a001): blind pre-split 16-gram connected-component split.

Reads pinned v02 source bytes through the (unmodified, read-only) v03 canonicalizer. Split labels from v01-v03 are never read.
Order of operations (all frozen before the first run):
  1. canonicalize all 100 items (v03 RFC canonicalizer),
  2. build G_16: union families that share any exact 16-word (NFKC+casefold, [^\\W_]+) sequence,
  3. quarantine giant boilerplate-glued components (>=10 items AND >=90% of cross-family glue 16-grams have doc-frequency >=3),
  4. assign each remaining component to dev/confirm by SHA256('omega-book-v04:component:'+min family id) first byte parity,
  5. verify independently by exact set intersection of 8..16-grams across splits.
No reshuffling is performed after step 4; any failed gate is a HOLD result.
"""
from __future__ import annotations
import gzip, hashlib, importlib.util, json, sys, time
from collections import Counter, defaultdict
from datetime import datetime, timezone
from pathlib import Path

sys.dont_write_bytecode = True
ROOT = Path(r"c:\code land\clean-rust")
EXP = ROOT / "experiments"
HERE = EXP / "omega-book-v04"
ATTEMPT = "15A-v04-a001"
RUN = HERE / "run-15a-v04-a001"
N = 16
GIANT_ITEMS = 10
GIANT_DF3_FRAC = 0.90
CPU_CAP = 90.0

def sha(b: bytes) -> str: return hashlib.sha256(b).hexdigest()
def utc() -> str: return datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z")

def load_v03():
    p = EXP / "omega-book-v03" / "scripts" / "build_omega_book_v03.py"
    spec = importlib.util.spec_from_file_location("v03_readonly", p)
    m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
    return m, sha(p.read_bytes())

def main():
    if RUN.exists():
        raise SystemExit(f"preserve existing attempt; output exists: {RUN}")
    c0, w0 = time.process_time(), time.perf_counter()
    RUN.mkdir(parents=True)
    try:
        v03, v03_sha = load_v03()
        manifest, mbytes = v03.read_locked_source_manifest()
        items, texts = v03.load_old_items(manifest)     # canonicalized; its v03 'split' value is discarded below
        for it in items: it.pop("split", None)
        toks = {i["item_id"]: v03.tokenize(i["text"]) for i in items}
        fam = {i["item_id"]: i["split_group"] for i in items}
        # ---- step 2: G16
        occ = defaultdict(set)
        for iid, t in toks.items():
            for k in range(len(t) - N + 1):
                occ[tuple(t[k:k + N])].add(iid)
        parent = {f: f for f in set(fam.values())}
        def find(x):
            while parent[x] != x:
                parent[x] = parent[parent[x]]; x = parent[x]
            return x
        cross_family = []        # (families tuple, df)
        for g, s in occ.items():
            fs = sorted({fam[i] for i in s})
            if len(fs) > 1:
                cross_family.append((tuple(fs), len(s)))
                for f in fs[1:]:
                    ra, rb = find(fs[0]), find(f)
                    if ra != rb: parent[ra] = rb
        comp_fams = defaultdict(list)
        for f in parent: comp_fams[find(f)].append(f)
        comps = {}
        for root, fl in comp_fams.items():
            fl = sorted(fl)
            cid = fl[0]
            members = sorted(i["item_id"] for i in items if fam[i["item_id"]] in fl)
            fs = set(fl)
            glue = [df for (f2, df) in cross_family if fs.issuperset(f2) or fs & set(f2)]
            frac3 = (sum(1 for d in glue if d >= 3) / len(glue)) if glue else 0.0
            giant = len(members) >= GIANT_ITEMS and frac3 >= GIANT_DF3_FRAC
            comps[cid] = {"component_id": cid, "families": fl, "items": members, "glue_16grams": len(glue), "glue_df_ge3_fraction": round(frac3, 4), "quarantined": giant}
        # ---- step 4: assignment
        for cid, c in comps.items():
            if c["quarantined"]:
                c["split"] = "QUARANTINE"
            else:
                c["split"] = "dev" if hashlib.sha256(("omega-book-v04:component:" + cid).encode()).digest()[0] % 2 == 0 else "confirm"
        item_comp = {m: cid for cid, c in comps.items() for m in c["items"]}
        for it in items: it["split"] = comps[item_comp[it["item_id"]]]["split"]
        kept = [i for i in items if i["split"] != "QUARANTINE"]
        quar = [i for i in items if i["split"] == "QUARANTINE"]
        # ---- write lock + raw
        lock = {"schema_version": "OMEGA-BOOK-V04-SPLIT-LOCK-v1",
                "scope": "Blind pre-split 16-gram connected-component split of canonicalized v02 source bytes; v01-v03 split labels never read.",
                "assignment": "SHA256(UTF8('omega-book-v04:component:' + min family id)); first byte even=dev, odd=confirm; giant boilerplate-glued components quarantined.",
                "quarantine_rule": {"min_items": GIANT_ITEMS, "min_fraction_of_cross_family_glue_16grams_with_df_ge3": GIANT_DF3_FRAC},
                "canonicalization_precedes_split": True, "ngram_words": N, "no_reshuffle": True,
                "components": [comps[k] for k in sorted(comps)],
                "protected": ["omega-book-v01", "omega-book-v02", "omega-book-v03", "15B-omega"]}
        lp = RUN / "SPLIT-LOCK-V04.json"; lp.write_text(json.dumps(lock, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        grouped = defaultdict(list)
        for it in kept: grouped[(it["split"], it["register"])].append(it)
        raw_out = {}
        for (sp, reg), rows in sorted(grouped.items()):
            rows.sort(key=lambda x: x["item_id"])
            p = RUN / "raw" / sp / f"{reg}.txt"; p.parent.mkdir(parents=True, exist_ok=True)
            with p.open("wb") as s:
                for r in rows:
                    d = r["text"].encode("utf-8"); r["corpus_path"] = p.relative_to(RUN).as_posix(); r["byte_start"] = s.tell(); s.write(d); r["byte_end"] = s.tell(); s.write(b"\n\n")
            raw_out[p.relative_to(RUN).as_posix()] = {"bytes": p.stat().st_size, "sha256": sha(p.read_bytes()), "items": len(rows)}
        # ---- step 5: independent verification (exact n-gram set intersection, no union-find)
        by_split = {"dev": set(), "confirm": set()}
        def grams(sp, k):
            out = set()
            for it in kept:
                if it["split"] == sp:
                    t = toks[it["item_id"]]
                    for j in range(len(t) - k + 1): out.add(tuple(t[j:j + k]))
            return out
        shared = {}
        for k in range(8, N + 1):
            shared[k] = len(grams("dev", k) & grams("confirm", k))
        max_run_lb = max([k for k, v in shared.items() if v > 0], default=0)   # largest k with a shared k-gram
        g8_dev, g8_conf = grams("dev", 8), grams("confirm", 8)
        cross8 = g8_dev & g8_conf
        positions = sum(max(0, len(toks[i["item_id"]]) - 7) for i in kept)
        cross8_rate = len(cross8) / max(1, positions)
        # which registers/items hold the residual 8-grams (hashes only; no phrase text stored)
        res_items = Counter()
        for it in kept:
            t = toks[it["item_id"]]
            for j in range(len(t) - 7):
                if tuple(t[j:j + 8]) in cross8: res_items[it["item_id"]] += 1
        # ---- gates
        sp_fams = defaultdict(set)
        for it in kept: sp_fams[it["split_group"]].add(it["split"])
        fam_cross = sorted(f for f, s in sp_fams.items() if len(s) != 1)
        comp_cross = sorted(cid for cid, c in comps.items() if not c["quarantined"] and len({i["split"] for i in kept if i["item_id"] in set(c["items"])}) != 1)
        dups = defaultdict(list)
        for it in kept: dups[it["text_sha256"]].append(it["item_id"])
        dup_groups = [v for v in dups.values() if len(v) > 1]
        docs = [x["text"] for x in kept if x["split"] == "dev"]
        sys.path.insert(0, str(EXP / "lg-c01-intervention-observatory-v01"))
        from substrates.vesper.v5_contact.voice_echo00 import LexicalStore8MiB
        store = LexicalStore8MiB(max_vocab=6500, dim_ri=128, top_ppmi_cols=96, seed=26500)
        fit = store.fit_corpus(docs)
        outp = RUN / "index" / "OMEGA-LEXICAL-STORE-V04.json"; outp.parent.mkdir(parents=True, exist_ok=True)
        saved = store.save_metered(outp)
        gates = {"family_crossings_zero": not fam_cross, "g16_component_crossings_zero": not comp_cross,
                 "cross_split_16gram_zero": shared[16] == 0, "max_cross_split_run_words_lt_16": max_run_lb < 16,
                 "exact_duplicate_documents_zero": not dup_groups, "build_errors_zero": True,
                 "dev_lexical_image_le_8mib": int(saved["bytes_on_disk"]) <= 8 * 1024 * 1024,
                 "incidental_8gram_residual_within_cap": len(cross8) <= 25 or cross8_rate <= 0.0005}
        status = "PASS_15A_V04_PRESEAL" if all(gates.values()) else "HOLD_15A_V04_PRESEAL_GATE"
        rows = [{k: v for k, v in x.items() if k != "text"} for x in items]
        sm = {"schema_version": "OMEGA-BOOK-V04-SOURCE-MANIFEST-v1", "campaign": "OMEGA-BOOK-V04", "attempt": ATTEMPT, "status": status,
              "scientific_qualification": "HOLD", "derived_from": {"v02_source_manifest_sha256": sha(mbytes), "v03_canonicalizer_script_sha256": v03_sha,
              "note": "v01-v03 remain immutable; source snapshots are referenced by pinned v02 digests, not recopied."},
              "split_lock": {"path": "SPLIT-LOCK-V04.json", "bytes": lp.stat().st_size, "sha256": sha(lp.read_bytes())},
              "item_count": len(rows), "kept": len(kept), "quarantined": len(quar),
              "split_counts": dict(Counter(i["split"] for i in kept)), "source_items": rows, "source_snapshots": manifest["source_snapshots"], "raw_outputs": raw_out,
              "limitations": ["Source bytes derive from the existing v02 acquisition; no new source acquisition.", "Quarantined items are excluded from both splits, not scored, and reduce register coverage.",
                              "Residual 8-gram overlap is counted, not classified as incidental.", "No 15B Omega scoring or confirmation access occurred."]}
        mb = json.dumps(sm, ensure_ascii=False, separators=(",", ":")).encode() + b"\n"; zz = gzip.compress(mb, compresslevel=9, mtime=0)
        (RUN / "SOURCE-MANIFEST-V01.json.gz").write_bytes(zz)
        (RUN / "results").mkdir(exist_ok=True)
        ver = {"shared_kgram_counts_dev_vs_confirm": shared, "largest_k_with_shared_kgram": max_run_lb, "cross_split_unique_8grams": len(cross8), "positions": positions,
               "cross8_fraction": cross8_rate, "cross8_by_item": dict(res_items), "residual_phrase_text_stored": False,
               "register_counts": {sp: dict(Counter(i["register"] for i in kept if i["split"] == sp)) for sp in ("dev", "confirm")},
               "quarantined_items": [{"item_id": q["item_id"], "register": q["register"], "split_group": q["split_group"], "text_sha256": q["text_sha256"], "text_bytes": q["text_bytes"]} for q in quar]}
        (RUN / "results" / "G16-INDEPENDENT-VERIFICATION-V01.json").write_text(json.dumps(ver, indent=2) + "\n", encoding="utf-8")
        cpu = round(time.process_time() - c0, 4)
        rcpt = {"schema_version": "OMEGA-BOOK-V04-PRESEAL-RECEIPT-v1", "campaign": "OMEGA-BOOK-V04", "attempt": ATTEMPT, "created_at_utc": utc(), "status": status,
                "scientific_qualification": "HOLD", "split_counts": dict(Counter(i["split"] for i in kept)), "quarantined": len(quar), "components": len(comps),
                "family_crossings": fam_cross, "g16_component_crossings": comp_cross, "duplicate_document_groups": dup_groups, "verification": ver, "lexical_image":
                {"implementation": "Vesper LexicalStore8MiB", "dev_documents": len(docs), "fit": fit, "output": {"path": "index/OMEGA-LEXICAL-STORE-V04.json", **saved}}, "gates": gates,
                "disposition": "SEALED_PRESEAL_CANDIDATE_NO_RESHUFFLE" if status.startswith("PASS") else "HOLD_NO_RESHUFFLE",
                "authority": {"15B_omega": "HOLD", "15C_15E": "HOLD", "qualification": "HOLD"},
                "resource": {"cpu_seconds": cpu, "wall_seconds": round(time.perf_counter() - w0, 4), "cpu_cap_seconds": CPU_CAP}, "script_sha256": sha(Path(__file__).read_bytes())}
        (RUN / "15A-V04-PRESEAL-RECEIPT-V01.json").write_text(json.dumps(rcpt, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        (RUN / "reproducibility").mkdir(exist_ok=True)
        import shutil; shutil.copy2(__file__, RUN / "reproducibility" / "build_omega_book_v04.py")
        mrows = [{"path": p.relative_to(RUN).as_posix(), "bytes": p.stat().st_size, "sha256": sha(p.read_bytes())} for p in sorted(RUN.rglob("*")) if p.is_file() and p.name != "SHA256-MANIFEST-V01.json"]
        (RUN / "SHA256-MANIFEST-V01.json").write_text(json.dumps({"schema_version": "OMEGA-BOOK-V04-SHA256-MANIFEST-v1", "files": mrows}, indent=2) + "\n", encoding="utf-8")
        print(json.dumps({"status": status, "cpu": cpu, "components": len(comps), "quarantined_items": len(quar), "splits": rcpt["split_counts"], "shared_kgrams": shared,
                          "cross8": len(cross8), "cross8_rate": cross8_rate, "lexical_bytes": saved["bytes_on_disk"], "gates": gates, "registers": ver["register_counts"]}, indent=1))
    except Exception as exc:
        f = {"campaign": "OMEGA-BOOK-V04", "attempt": ATTEMPT, "status": "FAILED_OR_PARTIAL", "error_type": type(exc).__name__, "error": str(exc),
             "cpu_seconds": round(time.process_time() - c0, 6), "wall_seconds": round(time.perf_counter() - w0, 6), "time_utc": utc()}
        (RUN / "BUILD-FAILURE-RECEIPT-V01.json").write_text(json.dumps(f, indent=2) + "\n", encoding="utf-8")
        raise

if __name__ == "__main__":
    main()
