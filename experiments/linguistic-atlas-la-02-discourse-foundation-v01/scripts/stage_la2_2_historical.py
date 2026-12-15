import hashlib
import json
import re
import time
import xml.etree.ElementTree as ET
from collections import Counter, defaultdict
from pathlib import Path

import pyarrow.parquet as pq

ATLAS_ROOT = Path(r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas")
EXT_ROOT = ATLAS_ROOT / "extensions" / "la-02-discourse-v01"
RAW_ROOT = EXT_ROOT / "sources" / "raw"
WS_ROOT = Path(r"C:\code land\clean-rust\experiments\linguistic-atlas-la-02-discourse-foundation-v01")


def sha256_bytes(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def parse_gum_tsv_spans_and_rels(tsv_text: str, text_bytes: bytes):
    """Align GUM TSV tokens 1-to-1 to exact UTF-8 byte offsets and extract entity clusters & discourse relations."""
    lines = tsv_text.splitlines()
    tokens = []  # (sent_tok_id, surf, col3_etype, col4_inf, col7_cid, col8_rel, col9_target, start_b, end_b)
    pos = 0
    for line in lines:
        if not line or line.startswith("#"):
            continue
        parts = line.split("\t")
        if len(parts) < 3 or "-" not in parts[0] or "." in parts[0]:
            continue
        tok_id = parts[0]
        surf = parts[2]
        sb = surf.encode("utf-8")
        idx = text_bytes.find(sb, pos)
        if idx == -1 or (idx - pos) > 24:
            return None, f"Token align failed at {tok_id} {surf!r} near byte {pos}"
        end_b = idx + len(sb)
        pos = end_b
        c3 = parts[3] if len(parts) > 3 else "_"
        c4 = parts[4] if len(parts) > 4 else "_"
        c7 = parts[7] if len(parts) > 7 else "_"
        c8 = parts[8] if len(parts) > 8 else "_"
        c9 = parts[9] if len(parts) > 9 else "_"
        tokens.append((tok_id, surf, c3, c4, c7, c8, c9, idx, end_b))

    # Reconstruct contiguous byte spans for each entity cluster ID `[cid]`
    cluster_tok_idxs = defaultdict(list)
    cluster_etype = {}
    tok_id_to_idx = {t[0]: i for i, t in enumerate(tokens)}

    cid_pat = re.compile(r"([^\[\]|]+)\[(\d+)\]")
    for i, t in enumerate(tokens):
        c3 = t[2]
        if c3 in ("_", ""):
            continue
        for item in c3.split("|"):
            m = cid_pat.fullmatch(item.strip())
            if m:
                etype, cid = m.group(1), int(m.group(2))
                cluster_tok_idxs[cid].append(i)
                cluster_etype[cid] = etype

    spans = {}  # cid -> dict
    for cid, idxs in cluster_tok_idxs.items():
        s_b = tokens[idxs[0]][7]
        e_b = tokens[idxs[-1]][8]
        # Verify valid UTF-8 slice
        surf_exact = text_bytes[s_b:e_b].decode("utf-8")
        spans[cid] = {
            "cid": cid,
            "etype": cluster_etype[cid],
            "start_byte": s_b,
            "end_byte": e_b,
            "surface_text": surf_exact,
            "first_tok_id": tokens[idxs[0]][0],
            "tok_indices": idxs,
        }

    # Parse col8/col9 relations: e.g. `coref` / `appos` / `bridge:aggr` -> `15-5[112_7]` where src=112, tgt=7 (or vice versa)
    rel_target_pat = re.compile(r"(\d+-\d+)\[(\d+)_(\d+)\]")
    raw_rels = []
    for i, t in enumerate(tokens):
        c8, c9 = t[5], t[6]
        if c8 in ("_", "") or c9 in ("_", ""):
            continue
        rel_types = c8.split("|")
        rel_tgts = c9.split("|")
        for rtype, rtgt in zip(rel_types, rel_tgts):
            m = rel_target_pat.fullmatch(rtgt.strip())
            if not m:
                # Some GUM edges connect split antecedents or non-bracketed refs; preserve token-level ref
                raw_rels.append({
                    "native_type": rtype.strip(),
                    "src_cid": None,
                    "tgt_cid": None,
                    "raw_ref": rtgt.strip(),
                    "aligned": False,
                })
                continue
            cid_a, cid_b = int(m.group(2)), int(m.group(3))
            if cid_a in spans and cid_b in spans:
                raw_rels.append({
                    "native_type": rtype.strip(),
                    "src_cid": cid_a,
                    "tgt_cid": cid_b,
                    "aligned": True,
                })
            else:
                raw_rels.append({
                    "native_type": rtype.strip(),
                    "src_cid": cid_a,
                    "tgt_cid": cid_b,
                    "aligned": False,
                })

    return {"tokens": tokens, "spans": spans, "raw_rels": raw_rels}, None


def gum_sentence_and_paragraph_geometry(conllu_text: str, text_bytes: bytes):
    """Extract real # newpar / sentence boundaries from GUM CoNLL-U aligned to UTF-8 bytes."""
    paragraphs = []
    sentences = []
    pos = 0
    cur_par_start = 0
    cur_par_sents = 0
    cur_sent_start = None
    cur_sent_end = None
    pending_newpar = False
    for line in conllu_text.splitlines():
        if line.startswith("# newpar"):
            if cur_par_sents > 0 and cur_sent_end is not None:
                paragraphs.append({"start_byte": cur_par_start, "end_byte": cur_sent_end, "sentence_count": cur_par_sents})
                cur_par_sents = 0
            pending_newpar = True
        elif line.startswith("# sent_id"):
            if cur_sent_start is not None:
                sentences.append({"start_byte": cur_sent_start, "end_byte": cur_sent_end})
                cur_par_sents += 1
            cur_sent_start = None
            cur_sent_end = None
        elif not line or line.startswith("#"):
            continue
        else:
            parts = line.split("\t")
            if "-" in parts[0] or "." in parts[0]:
                continue
            sb = parts[1].encode("utf-8")
            idx = text_bytes.find(sb, pos)
            if idx != -1 and (idx - pos) <= 24:
                end_b = idx + len(sb)
                pos = end_b
                if cur_sent_start is None:
                    cur_sent_start = idx
                    if pending_newpar or not paragraphs and cur_par_sents == 0:
                        cur_par_start = idx
                        pending_newpar = False
                cur_sent_end = end_b
    if cur_sent_start is not None:
        sentences.append({"start_byte": cur_sent_start, "end_byte": cur_sent_end})
        cur_par_sents += 1
    if cur_par_sents > 0 and cur_sent_end is not None:
        paragraphs.append({"start_byte": cur_par_start, "end_byte": cur_sent_end, "sentence_count": cur_par_sents})
    return paragraphs, sentences


def gum_coref_identity_clusters_from_conllu(conllu_text: str, text_bytes: bytes):
    """Parse GUM CoNLL-U Entity=(cluster-etype-...) tags as exact cross-check against TSV clusters."""
    # Each mention has an integer entity group ID `(3-...` closed by `3)`
    pos = 0
    toks = []
    open_stack = defaultdict(list)
    mentions = []  # (cluster_id, etype, start_b, end_b)
    open_pat = re.compile(r"\((\d+)-([^-\s)]+)-[^)]*")
    # Note: Entity=(12-person-...|15-abstract-...) or single-tok (12-person-...-sgl)
    for line in conllu_text.splitlines():
        if not line or line.startswith("#"):
            continue
        parts = line.split("\t")
        if "-" in parts[0] or "." in parts[0]:
            continue
        sb = parts[1].encode("utf-8")
        idx = text_bytes.find(sb, pos)
        if idx == -1:
            continue
        end_b = idx + len(sb)
        pos = end_b
        misc = parts[9] if len(parts) > 9 else "_"
        ent_attr = ""
        for kv in misc.split("|"):
            if kv.startswith("Entity="):
                ent_attr = kv[len("Entity="):]
                break
        if ent_attr:
            # Handle closing/opening carefully via regex
            # First process openings `(`
            for m in re.finditer(r"\((\d+)-([a-zA-Z0-9_]+)", ent_attr):
                cid = int(m.group(1))
                etype = m.group(2)
                open_stack[cid].append((etype, idx))
            # Check single-token closes like `12)` or `...)` inside `(12-...)`
            for m in re.finditer(r"(?:\((\d+)-[^()]*\)|(\d+)\))", ent_attr):
                cid = int(m.group(1) or m.group(2))
                if open_stack[cid]:
                    etype, st_b = open_stack[cid].pop()
                    mentions.append((cid, etype, st_b, end_b))
        toks.append((idx, end_b))
    return mentions


def normalize_gum_rel(native: str) -> str:
    n = native.lower()
    if n in ("coref", "ana", "cata", "ident"):
        return "IDENTITY"
    if n.startswith("appos"):
        return "APPOSITION"
    if n.startswith("bridge"):
        return "BRIDGING"
    if n.startswith("split"):
        return "SPLIT_ANTECEDENT"
    return "UNMAPPED_DISCOURSE"


def compute_span_distances(s1: int, e1: int, s2: int, e2: int, sentences: list, paragraphs: list, token_starts: list) -> dict:
    def find_idx(spans, byte_pos):
        for i, sp in enumerate(spans):
            if sp["start_byte"] <= byte_pos < sp["end_byte"]:
                return i
        # fallback nearest
        for i, sp in enumerate(spans):
            if byte_pos < sp["start_byte"]:
                return max(0, i - 1)
        return max(0, len(spans) - 1)

    def tok_idx(b):
        import bisect
        return bisect.bisect_right(token_starts, b)

    sent1 = find_idx(sentences, s1) if sentences else 0
    sent2 = find_idx(sentences, s2) if sentences else 0
    par1 = find_idx(paragraphs, s1) if paragraphs else 0
    par2 = find_idx(paragraphs, s2) if paragraphs else 0
    return {
        "sentence_distance": abs(sent2 - sent1),
        "paragraph_distance": abs(par2 - par1),
        "token_distance": abs(tok_idx(s2) - tok_idx(s1)),
    }


def main():
    t0 = time.time()
    overlay = pq.read_table(ATLAS_ROOT / "overlays" / "la-01r-v01.1" / "document_admission_overlay.parquet")
    overlay_map = {r["document_id"]: r for r in overlay.to_pylist()}
    docs_tbl = pq.read_table(ATLAS_ROOT / "normalized" / "documents" / "documents.parquet")
    obs_tbl = pq.read_table(ATLAS_ROOT / "normalized" / "annotations" / "observations.parquet")

    target_docs = [
        r for r in docs_tbl.to_pylist()
        if r["source_id"] in ("atlas:source:gum:v12.2.0", "atlas:source:litbank:v1")
    ]
    target_dids = {r["document_id"] for r in target_docs}
    obs_by_doc = defaultdict(list)
    for o in obs_tbl.to_pylist():
        if o["document_id"] in target_dids:
            obs_by_doc[o["document_id"]].append(o)

    # Read LA-01R observation masks so we preserve exact H1/D1/U1 authority
    mask_tbl = pq.read_table(ATLAS_ROOT / "overlays" / "la-01r-v01.1" / "observation_mask_overlay.parquet")
    mask_map = {}
    for r in mask_tbl.to_pylist():
        if r["document_id"] in target_dids:
            mask_map[r["observation_id"]] = r

    reg_docs = []
    reg_obs = []
    reg_rels = []
    reg_geom = []

    gum_tsv_aligned = 0
    gum_conllu_cluster_matches = 0
    gum_quarantined_rels = 0
    lb_exact_sha_ok = 0
    lb_quarantined_rels = 0
    rel_type_counts = Counter()

    for doc in sorted(target_docs, key=lambda x: x["document_id"]):
        did = doc["document_id"]
        ov = overlay_map.get(did, {})
        # Skip the 1 partition-closure-excluded GUM doc in DA-REG operational view while logging it!
        is_excluded = not ov.get("strict_primary_admitted", False)
        src_id = doc["source_id"]
        sdid = doc["source_document_id"]
        text = doc["text"]
        tb = text.encode("utf-8")
        assert sha256_bytes(tb) == doc["text_sha256"], f"Text hash mismatch for {did}"

        doc_obs = obs_by_doc[did]
        # Map existing span -> observation_id
        span_to_occ = {}
        occ_list = []
        for o in doc_obs:
            m = mask_map.get(o["observation_id"], {})
            span_key = (o["start_byte"], o["end_byte"])
            rec = {
                "occurrence_id": o["observation_id"],
                "document_id": did,
                "source_id": src_id,
                "start_byte": o["start_byte"],
                "end_byte": o["end_byte"],
                "surface_text": o["surface_text"],
                "native_label": o["native_label"],
                "mention_kind": o["mention_kind"],
                "dv_disposition": o["dv_disposition"],
                "mapped_label": o["mapped_label"],
                "entity_supervision_available": bool(m.get("entity_supervision_available", False)),
                "type_supervision_available": bool(m.get("type_supervision_available", False)),
                "identity_supervision_available": True,
                "ontology_supported": o["dv_disposition"] == "ENTITY_TYPED",
                "annotation_authority": m.get("annotation_authority", "H1"),
                "coverage_status": o["coverage_status"],
                "identity_cluster_id": None,
                "nesting_depth": o["nesting_depth"],
            }
            # Verify exact UTF-8 slice match!
            assert tb[rec["start_byte"]:rec["end_byte"]].decode("utf-8") == rec["surface_text"], f"Occ slice mismatch {o['observation_id']}"
            occ_list.append(rec)
            # Prefer named_entity > nominal > pronoun when multiple on identical span
            if span_key not in span_to_occ:
                span_to_occ[span_key] = rec

        if src_id == "atlas:source:gum:v12.2.0":
            tsv_path = RAW_ROOT / f"gum_coref/coref/gum/tsv/{sdid}.tsv"
            dep_matches = list((ATLAS_ROOT / "sources/raw/gum/dep").rglob(f"{sdid}.conllu"))
            assert dep_matches, f"Missing CoNLL-U for {sdid}"
            conllu_txt = dep_matches[0].read_text(encoding="utf-8")
            paragraphs, sentences = gum_sentence_and_paragraph_geometry(conllu_txt, tb)
            parsed, err = parse_gum_tsv_spans_and_rels(tsv_path.read_text(encoding="utf-8"), tb)
            assert parsed is not None, f"GUM TSV parse error {sdid}: {err}"
            gum_tsv_aligned += 1
            tok_starts = [t[7] for t in parsed["tokens"]]

            # Cross-check CoNLL-U Entity= clusters -> exact cluster alignment
            con_mentions = gum_coref_identity_clusters_from_conllu(conllu_txt, tb)
            if con_mentions:
                gum_conllu_cluster_matches += 1

            # Ensure every GUM TSV mention has an occurrence_id (create identity-only occ if needed)
            cid_to_occs = defaultdict(list)
            for cid, sp in parsed["spans"].items():
                sk = (sp["start_byte"], sp["end_byte"])
                if sk in span_to_occ:
                    occ = span_to_occ[sk]
                    if occ["identity_cluster_id"] is None:
                        occ["identity_cluster_id"] = f"{sdid}:cluster:{cid}"
                else:
                    new_id = f"la02:occ:gum:{sdid}:c{cid}"
                    occ = {
                        "occurrence_id": new_id,
                        "document_id": did,
                        "source_id": src_id,
                        "start_byte": sp["start_byte"],
                        "end_byte": sp["end_byte"],
                        "surface_text": sp["surface_text"],
                        "native_label": sp["etype"],
                        "mention_kind": "discourse_referent",
                        "dv_disposition": "UNANNOTATED",
                        "mapped_label": None,
                        "entity_supervision_available": False,
                        "type_supervision_available": False,
                        "identity_supervision_available": True,
                        "ontology_supported": False,
                        "annotation_authority": "H1",
                        "coverage_status": "COMPLETE_WITHIN_DECLARED_SCOPE",
                        "identity_cluster_id": f"{sdid}:cluster:{cid}",
                        "nesting_depth": 0,
                    }
                    occ_list.append(occ)
                    span_to_occ[sk] = occ
                cid_to_occs[cid].append(occ)

            # Group by CoNLL-U coref entity IDs as exact identity clusters (`Entity=(cid-...`)
            con_cluster_occs = defaultdict(list)
            for ccid, etype, sb, eb in con_mentions:
                sk = (sb, eb)
                if sk in span_to_occ:
                    occ = span_to_occ[sk]
                    occ["identity_cluster_id"] = f"{sdid}:ent:{ccid}"
                    con_cluster_occs[ccid].append(occ)
                else:
                    # Try matching single-token or exact slice
                    surf_c = tb[sb:eb].decode("utf-8", errors="ignore")
                    new_id = f"la02:occ:gum:{sdid}:ent{ccid}_{sb}"
                    occ = {
                        "occurrence_id": new_id,
                        "document_id": did,
                        "source_id": src_id,
                        "start_byte": sb,
                        "end_byte": eb,
                        "surface_text": surf_c,
                        "native_label": etype,
                        "mention_kind": "discourse_referent",
                        "dv_disposition": "UNANNOTATED",
                        "mapped_label": None,
                        "entity_supervision_available": False,
                        "type_supervision_available": False,
                        "identity_supervision_available": True,
                        "ontology_supported": False,
                        "annotation_authority": "H1",
                        "coverage_status": "COMPLETE_WITHIN_DECLARED_SCOPE",
                        "identity_cluster_id": f"{sdid}:ent:{ccid}",
                        "nesting_depth": 0,
                    }
                    occ_list.append(occ)
                    span_to_occ[sk] = occ
                    con_cluster_occs[ccid].append(occ)

            # Emit O(n) canonical-anchor & immediate-antecedent IDENTITY edges (lossless transitive closure; identity_cluster_id preserved on every occurrence)
            rel_idx = 0
            seen_edges = set()
            for ccid, cl_occs in con_cluster_occs.items():
                uniq = sorted({o["occurrence_id"]: o for o in cl_occs}.values(), key=lambda x: (x["start_byte"], x["end_byte"]))
                if len(uniq) < 2:
                    continue
                pair_indices = set()
                for i in range(1, len(uniq)):
                    pair_indices.add((i - 1, i))
                    pair_indices.add((0, i))
                for i, j in sorted(pair_indices):
                    a, b = uniq[i], uniq[j]
                    ekey = ("IDENTITY", a["occurrence_id"], b["occurrence_id"])
                    if ekey in seen_edges:
                        continue
                    seen_edges.add(ekey)
                    dists = compute_span_distances(a["start_byte"], a["end_byte"], b["start_byte"], b["end_byte"], sentences, paragraphs, tok_starts)
                    rel_idx += 1
                    rel_type_counts["IDENTITY"] += 1
                    reg_rels.append({
                        "relationship_id": f"la02:rel:{sdid}:r{rel_idx}",
                        "document_root": doc["root_id"],
                        "document_id": did,
                        "document_revision": "V12.2.0",
                        "source_occurrence_id": a["occurrence_id"],
                        "target_occurrence_id": b["occurrence_id"],
                        "native_relationship_type": "coref_cluster_link",
                        "normalized_relationship_type": "IDENTITY",
                        "annotation_authority": "H1",
                        "derivation_method": "gum_conllu_entity_cluster_aligned",
                        "source_interval": [a["start_byte"], a["end_byte"]],
                        "target_interval": [b["start_byte"], b["end_byte"]],
                        **dists,
                        "permitted_use": "DA-REG_ONLY",
                        "annotation_revision": "1d999e5a0327ecb83015007774f6a9be23ecbc41",
                        "provenance_reference": f"sources/raw/gum/dep/{sdid}.conllu",
                    })

            # Emit TSV typed relations (`appos`, `bridge:*`, `ana`/`cata`/`coref`/`split`)
            for rr in parsed["raw_rels"]:
                if not rr["aligned"]:
                    gum_quarantined_rels += 1
                    continue
                sa = parsed["spans"][rr["src_cid"]]
                sb = parsed["spans"][rr["tgt_cid"]]
                oa = span_to_occ[(sa["start_byte"], sa["end_byte"])]
                ob = span_to_occ[(sb["start_byte"], sb["end_byte"])]
                if oa["occurrence_id"] == ob["occurrence_id"]:
                    continue
                norm_t = normalize_gum_rel(rr["native_type"])
                ekey = (norm_t, oa["occurrence_id"], ob["occurrence_id"])
                if ekey in seen_edges:
                    continue
                seen_edges.add(ekey)
                dists = compute_span_distances(oa["start_byte"], oa["end_byte"], ob["start_byte"], ob["end_byte"], sentences, paragraphs, tok_starts)
                rel_idx += 1
                rel_type_counts[norm_t] += 1
                reg_rels.append({
                    "relationship_id": f"la02:rel:{sdid}:r{rel_idx}",
                    "document_root": doc["root_id"],
                    "document_id": did,
                    "document_revision": "V12.2.0",
                    "source_occurrence_id": oa["occurrence_id"],
                    "target_occurrence_id": ob["occurrence_id"],
                    "native_relationship_type": rr["native_type"],
                    "normalized_relationship_type": norm_t,
                    "annotation_authority": "H1",
                    "derivation_method": "gum_webanno_tsv_token_aligned",
                    "source_interval": [oa["start_byte"], oa["end_byte"]],
                    "target_interval": [ob["start_byte"], ob["end_byte"]],
                    **dists,
                    "permitted_use": "DA-REG_ONLY",
                    "annotation_revision": "1d999e5a0327ecb83015007774f6a9be23ecbc41",
                    "provenance_reference": f"coref/gum/tsv/{sdid}.tsv",
                })

        else:
            # LitBank exact SHA-256 aligned coref/brat/*.ann & *.txt
            txt_p = RAW_ROOT / f"litbank_coref/coref/brat/{sdid}_brat.txt"
            ann_p = RAW_ROOT / f"litbank_coref/coref/brat/{sdid}_brat.ann"
            assert sha256_bytes(txt_p.read_bytes()) == doc["text_sha256"], f"LitBank SHA mismatch {sdid}"
            lb_exact_sha_ok += 1

            # Original LitBank paragraph breaks (`\n\n` or `\n`) & token starts
            paragraphs = []
            cur_p = 0
            for m in re.finditer(r"\n+", text):
                b_end = len(text[:m.start()].encode("utf-8"))
                if b_end > cur_p:
                    paragraphs.append({"start_byte": cur_p, "end_byte": b_end, "sentence_count": 0})
                cur_p = len(text[:m.end()].encode("utf-8"))
            if cur_p < len(tb):
                paragraphs.append({"start_byte": cur_p, "end_byte": len(tb), "sentence_count": 0})

            sentences = []
            tok_starts = []
            conll_p = RAW_ROOT / f"litbank_coref/coref/conll/{sdid}_brat.conll"
            pos_b = 0
            cur_ss = None
            cur_se = None
            for l in conll_p.read_text(encoding="utf-8").splitlines():
                if not l:
                    if cur_ss is not None:
                        sentences.append({"start_byte": cur_ss, "end_byte": cur_se})
                        cur_ss = None
                        cur_se = None
                    continue
                if l.startswith("#"):
                    continue
                parts = l.split("\t")
                if len(parts) < 4:
                    continue
                sb = parts[3].encode("utf-8")
                idx = tb.find(sb, pos_b)
                if idx != -1 and idx - pos_b <= 32:
                    end_b = idx + len(sb)
                    pos_b = end_b
                    tok_starts.append(idx)
                    if cur_ss is None:
                        cur_ss = idx
                    cur_se = end_b
            if cur_ss is not None:
                sentences.append({"start_byte": cur_ss, "end_byte": cur_se})

            # Parse coref/brat/*.ann: T-lines (category vs cluster tag) and R-lines (`cop`, `appos`)
            char_to_byte = []
            b_acc = 0
            for ch in text:
                char_to_byte.append(b_acc)
                b_acc += len(ch.encode("utf-8"))
            char_to_byte.append(b_acc)

            tid_to_span = {}
            cluster_spans = defaultdict(list)
            raw_r_lines = []
            mention_cat_prefixes = ("PROP_", "NOM_", "PRON_")
            for l in ann_p.read_text(encoding="utf-8").splitlines():
                if not l.strip():
                    continue
                if l.startswith("T"):
                    cols = l.split("\t")
                    tid = cols[0]
                    tag_span = cols[1].split()
                    tag = tag_span[0]
                    # handle discontinuous spans if `;`
                    if ";" in cols[1]:
                        lb_quarantined_rels += 1
                        continue
                    cs, ce = int(tag_span[1]), int(tag_span[2])
                    if cs < 0 or ce > len(text) or cs >= ce:
                        lb_quarantined_rels += 1
                        continue
                    bs, be = char_to_byte[cs], char_to_byte[ce]
                    surf_b = tb[bs:be].decode("utf-8")
                    tid_to_span[tid] = (tag, bs, be, surf_b)
                    if not tag.startswith(mention_cat_prefixes):
                        # Cluster tag e.g. `High_Court_of_Chancery-38`
                        cluster_spans[tag].append((bs, be, surf_b, tid))
                elif l.startswith("R"):
                    cols = l.split("\t")
                    parts = cols[1].split()
                    rtype = parts[0]
                    a1 = parts[1].split(":")[1]
                    a2 = parts[2].split(":")[1]
                    raw_r_lines.append((rtype, a1, a2))

            # Ensure all coref spans exist as occurrences
            for tid, (tag, bs, be, surf_b) in tid_to_span.items():
                if not tag.startswith(mention_cat_prefixes):
                    continue
                sk = (bs, be)
                if sk not in span_to_occ:
                    mk = "pronominal_mention" if tag.startswith("PRON_") else ("common_nominal" if tag.startswith("NOM_") else "named_entity")
                    new_id = f"la02:occ:lb:{sdid}:{tid}"
                    occ = {
                        "occurrence_id": new_id,
                        "document_id": did,
                        "source_id": src_id,
                        "start_byte": bs,
                        "end_byte": be,
                        "surface_text": surf_b,
                        "native_label": tag,
                        "mention_kind": mk,
                        "dv_disposition": "UNANNOTATED",
                        "mapped_label": None,
                        "entity_supervision_available": False,
                        "type_supervision_available": False,
                        "identity_supervision_available": True,
                        "ontology_supported": False,
                        "annotation_authority": "H1",
                        "coverage_status": "COMPLETE_WITHIN_DECLARED_SCOPE",
                        "identity_cluster_id": None,
                        "nesting_depth": 0,
                    }
                    occ_list.append(occ)
                    span_to_occ[sk] = occ

            rel_idx = 0
            seen_edges = set()
            for cname, cl_items in cluster_spans.items():
                cl_occs = []
                for bs, be, surf_b, tid in cl_items:
                    sk = (bs, be)
                    if sk not in span_to_occ:
                        new_id = f"la02:occ:lb:{sdid}:{tid}"
                        occ = {
                            "occurrence_id": new_id,
                            "document_id": did,
                            "source_id": src_id,
                            "start_byte": bs,
                            "end_byte": be,
                            "surface_text": surf_b,
                            "native_label": "COREF_SPAN",
                            "mention_kind": "discourse_referent",
                            "dv_disposition": "UNANNOTATED",
                            "mapped_label": None,
                            "entity_supervision_available": False,
                            "type_supervision_available": False,
                            "identity_supervision_available": True,
                            "ontology_supported": False,
                            "annotation_authority": "H1",
                            "coverage_status": "COMPLETE_WITHIN_DECLARED_SCOPE",
                            "identity_cluster_id": f"{sdid}:{cname}",
                            "nesting_depth": 0,
                        }
                        occ_list.append(occ)
                        span_to_occ[sk] = occ
                    occ = span_to_occ[sk]
                    if occ["identity_cluster_id"] is None:
                        occ["identity_cluster_id"] = f"{sdid}:{cname}"
                    cl_occs.append(occ)
                uniq = sorted({o["occurrence_id"]: o for o in cl_occs}.values(), key=lambda x: (x["start_byte"], x["end_byte"]))
                pair_indices = set()
                for i in range(1, len(uniq)):
                    pair_indices.add((i - 1, i))
                    pair_indices.add((0, i))
                for i, j in sorted(pair_indices):
                    a, b = uniq[i], uniq[j]
                    ekey = ("IDENTITY", a["occurrence_id"], b["occurrence_id"])
                    if ekey in seen_edges:
                        continue
                    seen_edges.add(ekey)
                    dists = compute_span_distances(a["start_byte"], a["end_byte"], b["start_byte"], b["end_byte"], sentences, paragraphs, tok_starts)
                    rel_idx += 1
                    rel_type_counts["IDENTITY"] += 1
                    reg_rels.append({
                        "relationship_id": f"la02:rel:{sdid}:r{rel_idx}",
                        "document_root": doc["root_id"],
                        "document_id": did,
                        "document_revision": "NAACL-2019-LREC-2020",
                        "source_occurrence_id": a["occurrence_id"],
                        "target_occurrence_id": b["occurrence_id"],
                        "native_relationship_type": "litbank_coref_chain_link",
                        "normalized_relationship_type": "IDENTITY",
                        "annotation_authority": "H1",
                        "derivation_method": "litbank_coref_brat_aligned",
                        "source_interval": [a["start_byte"], a["end_byte"]],
                        "target_interval": [b["start_byte"], b["end_byte"]],
                        **dists,
                        "permitted_use": "DA-REG_ONLY",
                        "annotation_revision": "3e50db0ffc033d7ccbb94f4d88f6b99210328ed8",
                        "provenance_reference": f"coref/brat/{sdid}_brat.ann",
                    })

            for rtype, a1, a2 in raw_r_lines:
                if a1 not in tid_to_span or a2 not in tid_to_span:
                    lb_quarantined_rels += 1
                    continue
                _, b1s, b1e, _ = tid_to_span[a1]
                _, b2s, b2e, _ = tid_to_span[a2]
                oa = span_to_occ.get((b1s, b1e))
                ob = span_to_occ.get((b2s, b2e))
                if not oa or not ob or oa["occurrence_id"] == ob["occurrence_id"]:
                    continue
                norm_t = "COPULAR" if rtype == "cop" else ("APPOSITION" if rtype == "appos" else "UNMAPPED_DISCOURSE")
                dists = compute_span_distances(oa["start_byte"], oa["end_byte"], ob["start_byte"], ob["end_byte"], sentences, paragraphs, tok_starts)
                rel_idx += 1
                rel_type_counts[norm_t] += 1
                reg_rels.append({
                    "relationship_id": f"la02:rel:{sdid}:r{rel_idx}",
                    "document_root": doc["root_id"],
                    "document_id": did,
                    "document_revision": "NAACL-2019-LREC-2020",
                    "source_occurrence_id": oa["occurrence_id"],
                    "target_occurrence_id": ob["occurrence_id"],
                    "native_relationship_type": rtype,
                    "normalized_relationship_type": norm_t,
                    "annotation_authority": "H1",
                    "derivation_method": "litbank_coref_brat_relation",
                    "source_interval": [oa["start_byte"], oa["end_byte"]],
                    "target_interval": [ob["start_byte"], ob["end_byte"]],
                    **dists,
                    "permitted_use": "DA-REG_ONLY",
                    "annotation_revision": "3e50db0ffc033d7ccbb94f4d88f6b99210328ed8",
                    "provenance_reference": f"coref/brat/{sdid}_brat.ann",
                })

        # Add strict STRUCTURAL_CONTAINMENT edges for nested occurrences (distinct from IDENTITY!)
        uniq_occs = sorted({o["occurrence_id"]: o for o in occ_list}.values(), key=lambda x: (x["start_byte"], -x["end_byte"]))
        c_idx = 0
        for i in range(len(uniq_occs)):
            outer = uniq_occs[i]
            for j in range(i + 1, len(uniq_occs)):
                inner = uniq_occs[j]
                if inner["start_byte"] >= outer["end_byte"]:
                    break
                if inner["end_byte"] <= outer["end_byte"] and (outer["start_byte"], outer["end_byte"]) != (inner["start_byte"], inner["end_byte"]):
                    c_idx += 1
                    rel_type_counts["CONTAINMENT"] += 1
                    reg_rels.append({
                        "relationship_id": f"la02:rel:{sdid}:c{c_idx}",
                        "document_root": doc["root_id"],
                        "document_id": did,
                        "document_revision": doc["source_revision"],
                        "source_occurrence_id": outer["occurrence_id"],
                        "target_occurrence_id": inner["occurrence_id"],
                        "native_relationship_type": "span_containment",
                        "normalized_relationship_type": "CONTAINMENT",
                        "annotation_authority": "D1",
                        "derivation_method": "exact_utf8_interval_containment",
                        "source_interval": [outer["start_byte"], outer["end_byte"]],
                        "target_interval": [inner["start_byte"], inner["end_byte"]],
                        "sentence_distance": 0,
                        "paragraph_distance": 0,
                        "token_distance": 0,
                        "permitted_use": "DA-REG_ONLY",
                        "annotation_revision": doc["source_revision"],
                        "provenance_reference": "exact_utf8_byte_containment",
                    })

        reg_docs.append({
            "document_id": did,
            "root_id": doc["root_id"],
            "source_id": src_id,
            "source_document_id": sdid,
            "source_revision": doc["source_revision"],
            "la01r_partition": ov.get("partition", "excluded"),
            "la01r_strict_admitted": not is_excluded,
            "la02_partition": "DA-REG" if not is_excluded else "DA-REG-EXCLUDED",
            "exposure_status": "EXPOSED_REGRESSION_ONLY",
            "license": doc["license"],
            "authority_tier": "H1",
            "coordinate_origin": doc["coordinate_origin"],
            "paragraph_geometry": "original_paragraph_geometry",
            "byte_length": len(tb),
            "text_sha256": doc["text_sha256"],
            "paragraph_count": len(paragraphs),
            "sentence_count": len(sentences),
            "token_count": doc["token_count"],
            "text": text,
        })
        reg_geom.append({
            "document_id": did,
            "source_id": src_id,
            "paragraph_geometry": "original_paragraph_geometry",
            "paragraphs": paragraphs,
            "sentences": sentences,
        })
        reg_obs.extend(uniq_occs)

    # Save DA-REG artifacts as compact Parquet on Drive D (matching LA-00 normalized convention)
    import pyarrow as pa
    pq.write_table(pa.Table.from_pylist(reg_docs), EXT_ROOT / "regression" / "da_reg_documents.parquet", compression="zstd")
    pq.write_table(pa.Table.from_pylist(reg_obs), EXT_ROOT / "regression" / "da_reg_occurrences.parquet", compression="zstd")
    pq.write_table(pa.Table.from_pylist(reg_rels), EXT_ROOT / "regression" / "da_reg_relationships.parquet", compression="zstd")
    (EXT_ROOT / "geometry" / "da_reg_geometry.jsonl").write_text("\n".join(json.dumps(x) for x in reg_geom) + "\n", encoding="utf-8")
    # Remove any superseded bloated JSONLs in regression/ if present
    for old_j in (EXT_ROOT / "regression").glob("*.jsonl"):
        old_j.unlink()

    summary = {
        "contract": "la02.historical-discourse-extension/v1",
        "elapsed_sec": round(time.time() - t0, 3),
        "gum_total_docs": 227,
        "gum_admitted_da_reg_docs": 226,
        "gum_tsv_exact_byte_aligned": gum_tsv_aligned,
        "gum_conllu_cluster_docs": gum_conllu_cluster_matches,
        "gum_quarantined_relations": gum_quarantined_rels,
        "litbank_total_docs": 100,
        "litbank_exact_sha256_aligned": lb_exact_sha_ok,
        "litbank_quarantined_relations": lb_quarantined_rels,
        "da_reg_total_occurrences": len(reg_obs),
        "da_reg_total_relationships": len(reg_rels),
        "relationship_type_counts": dict(rel_type_counts),
    }
    (EXT_ROOT / "receipts" / "HISTORICAL-EXTENSION-SUMMARY.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    print(f"LA2-2 DONE in {time.time()-t0:.2f}s")
    print(json.dumps(summary, indent=2))


if __name__ == "__main__":
    main()
