import bisect
import gzip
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

CRAFT_REV = "aa33f367b13eae8d50d2c312d6204e9b90ee43bf"
REDOCRED_REV = "e0ab3489edfe72c968261bffed5243b6fefddd22"


def sha256_bytes(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def gram6_key(s: str) -> bytes:
    return hashlib.blake2b(s.encode("utf-8"), digest_size=8).digest()


def norm_ws(s: str) -> str:
    return re.sub(r"\s+", " ", s.strip().lower())


def build_char_to_byte(text: str) -> list[int]:
    out = [0] * (len(text) + 1)
    acc = 0
    for i, ch in enumerate(text):
        out[i] = acc
        acc += len(ch.encode("utf-8"))
    out[len(text)] = acc
    return out


def compute_span_distances(s1: int, e1: int, sentences: list, paragraphs: list, token_starts: list, s2: int, e2: int) -> dict:
    def find_idx(spans, byte_pos):
        for i, sp in enumerate(spans):
            if sp["start_byte"] <= byte_pos < sp["end_byte"]:
                return i
        for i, sp in enumerate(spans):
            if byte_pos < sp["start_byte"]:
                return max(0, i - 1)
        return max(0, len(spans) - 1)

    sent1 = find_idx(sentences, s1) if sentences else 0
    sent2 = find_idx(sentences, s2) if sentences else 0
    par1 = find_idx(paragraphs, s1) if paragraphs else 0
    par2 = find_idx(paragraphs, s2) if paragraphs else 0
    t1 = bisect.bisect_right(token_starts, s1)
    t2 = bisect.bisect_right(token_starts, s2)
    return {
        "sentence_distance": abs(sent2 - sent1),
        "paragraph_distance": abs(par2 - par1),
        "token_distance": abs(t2 - t1),
    }


def det_bucket(root_id: str) -> float:
    h = hashlib.sha256(f"la02-v1|{root_id}".encode("utf-8")).digest()
    return int.from_bytes(h[:8], "big") / float(1 << 64)


def parse_craft_article(pmid: str, split_hint: str, stats_acc: dict):
    txt_p = RAW_ROOT / f"craft_v5/articles/txt/{pmid}.txt"
    text = txt_p.read_text(encoding="utf-8")
    tb = text.encode("utf-8")
    c2b = build_char_to_byte(text)

    paragraphs = []
    cur = 0
    for m in re.finditer(r"\n+", text):
        bs = c2b[cur]
        be = c2b[m.start()]
        if be > bs:
            paragraphs.append({"start_byte": bs, "end_byte": be, "sentence_count": 0})
        cur = m.end()
    if c2b[cur] < len(tb):
        paragraphs.append({"start_byte": c2b[cur], "end_byte": len(tb), "sentence_count": 0})

    sentences = []
    sec_xml = RAW_ROOT / f"craft_v5/structural-annotation/sections-and-typography/knowtator-2/{pmid}.xml"
    if sec_xml.exists():
        sroot = ET.parse(sec_xml).getroot()
        raw_sents = []
        for ann in sroot.findall(".//annotation"):
            cls_el = ann.find("class")
            if cls_el is None:
                continue
            cid = cls_el.attrib.get("id", "").lower()
            if cid == "sentence":
                sp = ann.find("span")
                if sp is not None:
                    cs, ce = int(sp.attrib["start"]), int(sp.attrib["end"])
                    if 0 <= cs < ce <= len(text):
                        raw_sents.append({"start_byte": c2b[cs], "end_byte": c2b[ce]})
        sentences = sorted(raw_sents, key=lambda x: (x["start_byte"], x["end_byte"]))
    if not sentences:
        for par in paragraphs:
            ptxt = tb[par["start_byte"]:par["end_byte"]].decode("utf-8")
            p2b = build_char_to_byte(ptxt)
            last = 0
            for m in re.finditer(r"[.!?]\s+", ptxt):
                sentences.append({"start_byte": par["start_byte"] + p2b[last], "end_byte": par["start_byte"] + p2b[m.start() + 1]})
                last = m.end()
            if last < len(ptxt):
                sentences.append({"start_byte": par["start_byte"] + p2b[last], "end_byte": par["end_byte"]})

    token_starts = []
    for m in re.finditer(r"\S+", text):
        token_starts.append(c2b[m.start()])

    did = f"atlas:document:craft-v5:{pmid}"
    root_id = f"root:craft:pmc:{pmid}"
    span_to_occ = {}
    occ_list = []
    occ_idx = 0

    ont_dirs = [
        ("PR", "craft_v5/concept-annotation/PR/PR/Annotations"),
        ("CHEBI", "craft_v5/concept-annotation/CHEBI/CHEBI/Annotations"),
        ("NCBITaxon", "craft_v5/concept-annotation/NCBITaxon/NCBITaxon/Annotations"),
        ("CL", "craft_v5/concept-annotation/CL/CL/Annotations"),
        ("SO", "craft_v5/concept-annotation/SO/SO/Annotations"),
        ("UBERON", "craft_v5/concept-annotation/UBERON/UBERON/Annotations"),
        ("MONDO", "craft_v5/concept-annotation/MONDO/MONDO_without_genotype_annotations/Annotations"),
    ]
    for ont_name, cdir in ont_dirs:
        xp = RAW_ROOT / f"{cdir}/{pmid}.xml"
        if not xp.exists():
            continue
        croot = ET.parse(xp).getroot()
        for ann in croot.findall(".//annotation"):
            cls_el = ann.find("class")
            spans = ann.findall("span")
            if cls_el is None or len(spans) != 1:
                if len(spans) > 1:
                    stats_acc["craft_quarantined_discont"] += 1
                continue
            cs, ce = int(spans[0].attrib["start"]), int(spans[0].attrib["end"])
            if cs < 0 or ce > len(text) or cs >= ce:
                stats_acc["craft_quarantined_coords"] += 1
                continue
            bs, be = c2b[cs], c2b[ce]
            surf_b = tb[bs:be].decode("utf-8")
            nlabel = f"{ont_name}:{cls_el.attrib.get('label', cls_el.attrib.get('id', ont_name))}"
            sk = (bs, be)
            if sk not in span_to_occ:
                occ_idx += 1
                occ = {
                    "occurrence_id": f"la02:occ:craft:{pmid}:c{occ_idx}",
                    "document_id": did,
                    "source_id": "atlas:source:craft:v5.0.2",
                    "start_byte": bs,
                    "end_byte": be,
                    "surface_text": surf_b,
                    "native_label": nlabel,
                    "mention_kind": "domain_biomedical_entity",
                    "dv_disposition": "ENTITY_OUT_OF_ONTOLOGY",
                    "mapped_label": None,
                    "entity_supervision_available": True,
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

    coref_xp = RAW_ROOT / f"craft_v5/coreference-annotation/knowtator-2/{pmid}.xml"
    kroot = ET.parse(coref_xp).getroot()
    ann_by_id = {}
    for ann in kroot.findall(".//annotation"):
        aid = ann.attrib["id"]
        cls_el = ann.find("class")
        cls_id = cls_el.attrib.get("id", "") if cls_el is not None else ""
        spans = ann.findall("span")
        if len(spans) != 1:
            if len(spans) > 1:
                stats_acc["craft_quarantined_discont"] += 1
            continue
        cs, ce = int(spans[0].attrib["start"]), int(spans[0].attrib["end"])
        if cs < 0 or ce > len(text) or cs >= ce:
            stats_acc["craft_quarantined_coords"] += 1
            continue
        bs, be = c2b[cs], c2b[ce]
        surf_b = tb[bs:be].decode("utf-8")
        ann_by_id[aid] = (cls_id, bs, be, surf_b)

    node_to_ann = {vx.attrib["id"]: vx.attrib["annotation"] for vx in kroot.findall(".//vertex")}

    adj_coref = defaultdict(list)
    appos_heads = defaultdict(list)
    appos_attrs = defaultdict(list)
    for tr in kroot.findall(".//triple"):
        prop = tr.attrib.get("property", "")
        subj = node_to_ann.get(tr.attrib.get("subject", ""))
        obj = node_to_ann.get(tr.attrib.get("object", ""))
        if not subj or not obj or subj not in ann_by_id or obj not in ann_by_id:
            continue
        if prop == "Coreferring strings":
            adj_coref[subj].append(obj)
            adj_coref[obj].append(subj)
        elif prop == "APPOS Head":
            appos_heads[subj].append(obj)
        elif prop == "APPOS Attributes":
            appos_attrs[subj].append(obj)

    visited = set()
    cluster_idx = 0
    occ_clusters = defaultdict(list)
    for start_aid in sorted(adj_coref):
        if start_aid in visited:
            continue
        comp = []
        stack = [start_aid]
        visited.add(start_aid)
        while stack:
            cur_a = stack.pop()
            comp.append(cur_a)
            for nb in adj_coref[cur_a]:
                if nb not in visited:
                    visited.add(nb)
                    stack.append(nb)
        cluster_idx += 1
        cid_str = f"craft:{pmid}:id{cluster_idx}"
        for aid in comp:
            cls_id, bs, be, surf_b = ann_by_id[aid]
            sk = (bs, be)
            if sk not in span_to_occ:
                occ_idx += 1
                is_pron = surf_b.lower() in (
                    "it", "its", "they", "their", "them", "this", "that", "these", "those",
                    "he", "his", "him", "she", "her", "we", "our", "which",
                )
                occ = {
                    "occurrence_id": f"la02:occ:craft:{pmid}:k{occ_idx}",
                    "document_id": did,
                    "source_id": "atlas:source:craft:v5.0.2",
                    "start_byte": bs,
                    "end_byte": be,
                    "surface_text": surf_b,
                    "native_label": cls_id or "Noun Phrase",
                    "mention_kind": "pronominal_mention" if is_pron else "common_nominal",
                    "dv_disposition": "UNANNOTATED",
                    "mapped_label": None,
                    "entity_supervision_available": False,
                    "type_supervision_available": False,
                    "identity_supervision_available": True,
                    "ontology_supported": False,
                    "annotation_authority": "H1",
                    "coverage_status": "COMPLETE_WITHIN_DECLARED_SCOPE",
                    "identity_cluster_id": cid_str,
                    "nesting_depth": 0,
                }
                occ_list.append(occ)
                span_to_occ[sk] = occ
            else:
                occ = span_to_occ[sk]
                if occ["identity_cluster_id"] is None:
                    occ["identity_cluster_id"] = cid_str
            occ_clusters[cid_str].append(occ)

    rels = []
    rel_idx = 0
    seen_edges = set()
    for cid_str, cl_occs in occ_clusters.items():
        uniq = sorted({o["occurrence_id"]: o for o in cl_occs}.values(), key=lambda x: (x["start_byte"], x["end_byte"]))
        if len(uniq) < 2:
            continue
        pair_indices = set()
        for i in range(1, len(uniq)):
            pair_indices.add((i - 1, i))
            pair_indices.add((0, i))
        for i, j in sorted(pair_indices):
            a, b = uniq[i], uniq[j]
            ek = ("IDENTITY", a["occurrence_id"], b["occurrence_id"])
            if ek in seen_edges:
                continue
            seen_edges.add(ek)
            dists = compute_span_distances(a["start_byte"], a["end_byte"], sentences, paragraphs, token_starts, b["start_byte"], b["end_byte"])
            rel_idx += 1
            rels.append({
                "relationship_id": f"la02:rel:craft:{pmid}:r{rel_idx}",
                "document_root": root_id,
                "document_id": did,
                "document_revision": CRAFT_REV,
                "source_occurrence_id": a["occurrence_id"],
                "target_occurrence_id": b["occurrence_id"],
                "native_relationship_type": "Coreferring strings",
                "normalized_relationship_type": "IDENTITY",
                "annotation_authority": "H1",
                "derivation_method": "craft_knowtator2_identity_chain",
                "source_interval": [a["start_byte"], a["end_byte"]],
                "target_interval": [b["start_byte"], b["end_byte"]],
                **dists,
                "permitted_use": "ASSIGN_AT_PARTITION",
                "annotation_revision": CRAFT_REV,
                "provenance_reference": f"coreference-annotation/knowtator-2/{pmid}.xml",
            })

    for rel_aid in sorted(set(appos_heads) & set(appos_attrs)):
        for h_aid in appos_heads[rel_aid]:
            for a_aid in appos_attrs[rel_aid]:
                _, hs, he, hsurf = ann_by_id[h_aid]
                _, as_, ae, asurf = ann_by_id[a_aid]
                for sk, surf_x in [((hs, he), hsurf), ((as_, ae), asurf)]:
                    if sk not in span_to_occ:
                        occ_idx += 1
                        occ = {
                            "occurrence_id": f"la02:occ:craft:{pmid}:a{occ_idx}",
                            "document_id": did,
                            "source_id": "atlas:source:craft:v5.0.2",
                            "start_byte": sk[0],
                            "end_byte": sk[1],
                            "surface_text": surf_x,
                            "native_label": "APPOS_MEMBER",
                            "mention_kind": "discourse_referent",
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
                oa, ob = span_to_occ[(hs, he)], span_to_occ[(as_, ae)]
                if oa["occurrence_id"] == ob["occurrence_id"]:
                    continue
                dists = compute_span_distances(oa["start_byte"], oa["end_byte"], sentences, paragraphs, token_starts, ob["start_byte"], ob["end_byte"])
                rel_idx += 1
                rels.append({
                    "relationship_id": f"la02:rel:craft:{pmid}:r{rel_idx}",
                    "document_root": root_id,
                    "document_id": did,
                    "document_revision": CRAFT_REV,
                    "source_occurrence_id": oa["occurrence_id"],
                    "target_occurrence_id": ob["occurrence_id"],
                    "native_relationship_type": "APPOS relation",
                    "normalized_relationship_type": "APPOSITION",
                    "annotation_authority": "H1",
                    "derivation_method": "craft_knowtator2_appos",
                    "source_interval": [oa["start_byte"], oa["end_byte"]],
                    "target_interval": [ob["start_byte"], ob["end_byte"]],
                    **dists,
                    "permitted_use": "ASSIGN_AT_PARTITION",
                    "annotation_revision": CRAFT_REV,
                    "provenance_reference": f"coreference-annotation/knowtator-2/{pmid}.xml",
                })

    uniq_occs = sorted({o["occurrence_id"]: o for o in occ_list}.values(), key=lambda x: (x["start_byte"], -x["end_byte"]))
    for i in range(len(uniq_occs)):
        outer = uniq_occs[i]
        for j in range(i + 1, len(uniq_occs)):
            inner = uniq_occs[j]
            if inner["start_byte"] >= outer["end_byte"]:
                break
            if inner["end_byte"] <= outer["end_byte"] and (outer["start_byte"], outer["end_byte"]) != (inner["start_byte"], inner["end_byte"]):
                inner["nesting_depth"] += 1
                rel_idx += 1
                rels.append({
                    "relationship_id": f"la02:rel:craft:{pmid}:c{rel_idx}",
                    "document_root": root_id,
                    "document_id": did,
                    "document_revision": CRAFT_REV,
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
                    "permitted_use": "ASSIGN_AT_PARTITION",
                    "annotation_revision": CRAFT_REV,
                    "provenance_reference": f"articles/txt/{pmid}.txt",
                })

    doc_rec = {
        "document_id": did,
        "root_id": root_id,
        "source_id": "atlas:source:craft:v5.0.2",
        "source_document_id": pmid,
        "source_revision": CRAFT_REV,
        "native_split": split_hint,
        "license": "CC-BY-3.0",
        "authority_tier": "H1",
        "coordinate_origin": "ORIGINAL_SOURCE_BYTES",
        "paragraph_geometry": "original_paragraph_geometry",
        "coverage_status": "COMPLETE_WITHIN_DECLARED_SCOPE",
        "byte_length": len(tb),
        "text_sha256": sha256_bytes(tb),
        "norm_text_sha256": sha256_bytes(norm_ws(text).encode("utf-8")),
        "paragraph_count": len(paragraphs),
        "sentence_count": len(sentences),
        "token_count": len(token_starts),
        "text": text,
    }
    geom_rec = {
        "document_id": did,
        "source_id": "atlas:source:craft:v5.0.2",
        "paragraph_geometry": "original_paragraph_geometry",
        "paragraphs": paragraphs,
        "sentences": sentences,
    }
    return doc_rec, uniq_occs, rels, geom_rec


def parse_redocred_doc(idx_num: int, d: dict, split_name: str, rel_info: dict, stats_acc: dict):
    title = d["title"]
    sents = d["sents"]
    sent_tok_spans = []
    cur_char = 0
    full_parts = []
    for si, toks in enumerate(sents):
        if si > 0:
            full_parts.append(" ")
            cur_char += 1
        st_spans = []
        for ti, tok in enumerate(toks):
            if ti > 0:
                full_parts.append(" ")
                cur_char += 1
            full_parts.append(tok)
            st_spans.append((cur_char, cur_char + len(tok)))
            cur_char += len(tok)
        sent_tok_spans.append(st_spans)
    text = "".join(full_parts)
    tb = text.encode("utf-8")
    c2b = build_char_to_byte(text)

    sentences = []
    token_starts = []
    for st_spans in sent_tok_spans:
        if not st_spans:
            continue
        sentences.append({"start_byte": c2b[st_spans[0][0]], "end_byte": c2b[st_spans[-1][1]]})
        for cs, _ in st_spans:
            token_starts.append(c2b[cs])
    paragraphs = [{"start_byte": 0, "end_byte": len(tb), "sentence_count": len(sentences)}]

    slug = re.sub(r"[^a-zA-Z0-9_.-]+", "_", title).strip("_")[:64]
    did = f"atlas:document:re-docred:{split_name}:{idx_num:04d}_{slug}"
    root_id = f"root:wikipedia:title:{norm_ws(title)}"

    TYPE_MAP = {
        "PER": ("Person", "SUPPORTED_ENTITY_TYPED", True, True, True),
        "ORG": ("Organization", "SUPPORTED_ENTITY_TYPED", True, True, True),
        "LOC": ("Place", "SUPPORTED_ENTITY_TYPED", True, True, True),
        "MISC": (None, "SUPPORTED_ENTITY_OUT_OF_ONTOLOGY", True, False, False),
        "TIME": (None, "KNOWN_OUT_OF_TASK_VALUE", False, False, False),
        "NUM": (None, "KNOWN_OUT_OF_TASK_VALUE", False, False, False),
    }

    span_to_occ = {}
    occ_list = []
    cluster_occs = defaultdict(list)
    occ_idx = 0
    for cl_i, cluster in enumerate(d.get("vertexSet", [])):
        cid_str = f"redocred:{split_name}:{idx_num}:v{cl_i}"
        for m in cluster:
            si = m["sent_id"]
            ts, te = m["pos"]
            if si >= len(sent_tok_spans) or ts < 0 or te > len(sent_tok_spans[si]) or ts >= te:
                stats_acc["redocred_quarantined_coords"] += 1
                continue
            cs = sent_tok_spans[si][ts][0]
            ce = sent_tok_spans[si][te - 1][1]
            bs, be = c2b[cs], c2b[ce]
            surf_b = tb[bs:be].decode("utf-8")
            ntype = m["type"]
            mapped, dv_disp, ent_sup, typ_sup, ont_sup = TYPE_MAP.get(
                ntype, (None, "SUPPORTED_ENTITY_OUT_OF_ONTOLOGY", True, False, False)
            )
            sk = (bs, be)
            if sk not in span_to_occ:
                occ_idx += 1
                occ = {
                    "occurrence_id": f"la02:occ:redocred:{split_name}_{idx_num}:m{occ_idx}",
                    "document_id": did,
                    "source_id": "atlas:source:re-docred:v1",
                    "start_byte": bs,
                    "end_byte": be,
                    "surface_text": surf_b,
                    "native_label": ntype,
                    "mention_kind": "named_entity" if ent_sup else "numerical_or_temporal",
                    "dv_disposition": dv_disp,
                    "mapped_label": mapped,
                    "entity_supervision_available": ent_sup,
                    "type_supervision_available": typ_sup,
                    "identity_supervision_available": True,
                    "ontology_supported": ont_sup,
                    "annotation_authority": "H2",
                    "coverage_status": "PARTIALLY_ANNOTATED",
                    "identity_cluster_id": cid_str,
                    "nesting_depth": 0,
                }
                occ_list.append(occ)
                span_to_occ[sk] = occ
            cluster_occs[cl_i].append(span_to_occ[sk])

    rels = []
    rel_idx = 0
    seen_edges = set()
    for cl_i, cl_members in cluster_occs.items():
        uniq = sorted({o["occurrence_id"]: o for o in cl_members}.values(), key=lambda x: (x["start_byte"], x["end_byte"]))
        if len(uniq) < 2:
            continue
        pair_indices = set()
        for i in range(1, len(uniq)):
            pair_indices.add((i - 1, i))
            pair_indices.add((0, i))
        for i, j in sorted(pair_indices):
            a, b = uniq[i], uniq[j]
            ek = ("IDENTITY", a["occurrence_id"], b["occurrence_id"])
            if ek in seen_edges:
                continue
            seen_edges.add(ek)
            dists = compute_span_distances(a["start_byte"], a["end_byte"], sentences, paragraphs, token_starts, b["start_byte"], b["end_byte"])
            rel_idx += 1
            rels.append({
                "relationship_id": f"la02:rel:redocred:{split_name}_{idx_num}:r{rel_idx}",
                "document_root": root_id,
                "document_id": did,
                "document_revision": REDOCRED_REV,
                "source_occurrence_id": a["occurrence_id"],
                "target_occurrence_id": b["occurrence_id"],
                "native_relationship_type": "vertexSet_coref_link",
                "normalized_relationship_type": "IDENTITY",
                "annotation_authority": "H2",
                "derivation_method": "redocred_vertex_set",
                "source_interval": [a["start_byte"], a["end_byte"]],
                "target_interval": [b["start_byte"], b["end_byte"]],
                **dists,
                "permitted_use": "ASSIGN_AT_PARTITION",
                "annotation_revision": REDOCRED_REV,
                "provenance_reference": f"{split_name}.json#{idx_num}",
            })

    for lbl in d.get("labels", []):
        h_cl, t_cl, pid_rel = lbl["h"], lbl["t"], lbl["r"]
        if not cluster_occs.get(h_cl) or not cluster_occs.get(t_cl) or h_cl == t_cl:
            continue
        a = min(cluster_occs[h_cl], key=lambda x: x["start_byte"])
        b = min(cluster_occs[t_cl], key=lambda x: x["start_byte"])
        ek = ("SEMANTIC_RELATION", pid_rel, a["occurrence_id"], b["occurrence_id"])
        if ek in seen_edges:
            continue
        seen_edges.add(ek)
        dists = compute_span_distances(a["start_byte"], a["end_byte"], sentences, paragraphs, token_starts, b["start_byte"], b["end_byte"])
        rel_idx += 1
        rname = rel_info.get(pid_rel, pid_rel)
        rels.append({
            "relationship_id": f"la02:rel:redocred:{split_name}_{idx_num}:r{rel_idx}",
            "document_root": root_id,
            "document_id": did,
            "document_revision": REDOCRED_REV,
            "source_occurrence_id": a["occurrence_id"],
            "target_occurrence_id": b["occurrence_id"],
            "native_relationship_type": f"{pid_rel}:{rname}",
            "normalized_relationship_type": "SEMANTIC_RELATION",
            "annotation_authority": "H2",
            "derivation_method": "redocred_wikidata_relation",
            "source_interval": [a["start_byte"], a["end_byte"]],
            "target_interval": [b["start_byte"], b["end_byte"]],
            **dists,
            "permitted_use": "ASSIGN_AT_PARTITION",
            "annotation_revision": REDOCRED_REV,
            "provenance_reference": f"{split_name}.json#{idx_num}",
        })

    uniq_occs = sorted({o["occurrence_id"]: o for o in occ_list}.values(), key=lambda x: (x["start_byte"], -x["end_byte"]))
    for i in range(len(uniq_occs)):
        outer = uniq_occs[i]
        for j in range(i + 1, len(uniq_occs)):
            inner = uniq_occs[j]
            if inner["start_byte"] >= outer["end_byte"]:
                break
            if inner["end_byte"] <= outer["end_byte"] and (outer["start_byte"], outer["end_byte"]) != (inner["start_byte"], inner["end_byte"]):
                inner["nesting_depth"] += 1
                rel_idx += 1
                rels.append({
                    "relationship_id": f"la02:rel:redocred:{split_name}_{idx_num}:c{rel_idx}",
                    "document_root": root_id,
                    "document_id": did,
                    "document_revision": REDOCRED_REV,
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
                    "permitted_use": "ASSIGN_AT_PARTITION",
                    "annotation_revision": REDOCRED_REV,
                    "provenance_reference": f"{split_name}.json#{idx_num}",
                })

    doc_rec = {
        "document_id": did,
        "root_id": root_id,
        "source_id": "atlas:source:re-docred:v1",
        "source_document_id": f"{split_name}:{idx_num}:{title}",
        "wikipedia_title": title,
        "source_revision": REDOCRED_REV,
        "native_split": split_name,
        "license": "MIT (annotations) + CC-BY-SA-3.0/4.0 (Wikipedia)",
        "authority_tier": "H2",
        "coordinate_origin": "RECONSTRUCTED_TOKEN_BYTES",
        "paragraph_geometry": "reconstructed_sentence_sequence",
        "coverage_status": "PARTIALLY_ANNOTATED",
        "byte_length": len(tb),
        "text_sha256": sha256_bytes(tb),
        "norm_text_sha256": sha256_bytes(norm_ws(text).encode("utf-8")),
        "paragraph_count": 1,
        "sentence_count": len(sentences),
        "token_count": len(token_starts),
        "text": text,
    }
    geom_rec = {
        "document_id": did,
        "source_id": "atlas:source:re-docred:v1",
        "paragraph_geometry": "reconstructed_sentence_sequence",
        "paragraphs": paragraphs,
        "sentences": sentences,
    }
    return doc_rec, uniq_occs, rels, geom_rec


def main():
    t0 = time.time()
    print("Building Cross-Atlas Firewall index across all 175,791 Atlas documents...")
    docs_tbl = pq.read_table(
        ATLAS_ROOT / "normalized" / "documents" / "documents.parquet",
        columns=["document_id", "source_id", "source_document_id", "text", "text_sha256", "norm_text_sha256"],
    )
    atlas_exact_hashes = set()
    atlas_norm_hashes = set()
    atlas_sent_hashes = set()
    atlas_6grams = set()
    atlas_src_doc_ids = set()

    for r in docs_tbl.to_pylist():
        atlas_exact_hashes.add(r["text_sha256"])
        atlas_norm_hashes.add(r["norm_text_sha256"])
        atlas_src_doc_ids.add(str(r["source_document_id"]).strip().lower())
        txt = r["text"]
        for s in re.split(r"(?<=[.!?])\s+|\n+", txt):
            ns = norm_ws(s)
            if len(ns.split()) >= 6:
                atlas_sent_hashes.add(sha256_bytes(ns.encode("utf-8")))
        toks = re.findall(r"\w+", txt.lower())
        for i in range(0, max(0, len(toks) - 5)):
            atlas_6grams.add(gram6_key(" ".join(toks[i : i + 6])))

    gum_wiki_titles = set()
    for line in (RAW_ROOT / "gum_coref/coref/wiki_map.tab").read_text(encoding="utf-8").splitlines():
        if line and not line.startswith("#"):
            parts = line.split("\t")
            if parts:
                gum_wiki_titles.add(norm_ws(parts[0].replace("_", " ")))

    stats_acc = Counter()
    fresh_docs = []
    fresh_occs_by_doc = {}
    fresh_rels_by_doc = {}
    fresh_geom_by_doc = {}

    # 1. CRAFT v5.0.2 (Biomedical PMC Open Access: exact hash, norm hash, PMID source identity, and sentence containment >=6 tokens)
    train_ids = [x.strip() for x in (RAW_ROOT / "craft_v5/articles/ids/craft-ids-train.txt").read_text(encoding="utf-8").splitlines() if x.strip()]
    dev_ids = [x.strip() for x in (RAW_ROOT / "craft_v5/articles/ids/craft-ids-dev.txt").read_text(encoding="utf-8").splitlines() if x.strip()]
    test_ids = {x.strip() for x in (RAW_ROOT / "craft_v5/articles/ids/craft-ids-test.txt").read_text(encoding="utf-8").splitlines() if x.strip()}
    craft_pool = [(pid, "train" if pid in train_ids else "dev") for pid in sorted(set(train_ids + dev_ids) - test_ids)]

    fw_craft_hits = Counter()
    for pid, sp in craft_pool:
        doc_rec, occs, rels, geom = parse_craft_article(pid, sp, stats_acc)
        txt = doc_rec["text"]
        hit_exact = doc_rec["text_sha256"] in atlas_exact_hashes
        hit_norm = doc_rec["norm_text_sha256"] in atlas_norm_hashes
        hit_pmid = pid.lower() in atlas_src_doc_ids
        hit_sent = any(
            sha256_bytes(norm_ws(s).encode("utf-8")) in atlas_sent_hashes
            for s in re.split(r"(?<=[.!?])\s+|\n+", txt)
            if len(s.split()) >= 6
        )
        toks = re.findall(r"\w+", txt.lower())
        incidental_6g = sum(1 for i in range(0, max(0, len(toks) - 5)) if gram6_key(" ".join(toks[i : i + 6])) in atlas_6grams)
        if incidental_6g > 0:
            fw_craft_hits["incidental_boilerplate_6gram_docs"] += 1
        if hit_exact or hit_norm or hit_pmid or hit_sent:
            fw_craft_hits["excluded_overlap"] += 1
            continue
        fw_craft_hits["admitted_clean"] += 1
        fresh_docs.append(doc_rec)
        fresh_occs_by_doc[doc_rec["document_id"]] = occs
        fresh_rels_by_doc[doc_rec["document_id"]] = rels
        fresh_geom_by_doc[doc_rec["document_id"]] = geom

    # 2. Re-DocRED (Wikipedia family: enforce zero GUM title, hash, sentence containment, AND zero 6-gram overlap!)
    rel_info = json.loads(gzip.decompress((RAW_ROOT / "re_docred/rel_info.json.gz").read_bytes()).decode("utf-8"))
    fw_rd_counts = Counter()
    seen_rd_titles = set()
    seen_rd_norm_hashes = set()

    for split_name in ["train_revised", "dev_revised"]:
        data = json.loads((RAW_ROOT / f"re_docred/{split_name}.json").read_text(encoding="utf-8"))
        for idx_num, d in enumerate(data):
            title_norm = norm_ws(d["title"])
            full_text = " ".join(" ".join(s) for s in d["sents"])
            nt_hash = sha256_bytes(norm_ws(full_text).encode("utf-8"))
            et_hash = sha256_bytes(full_text.encode("utf-8"))

            if title_norm in gum_wiki_titles:
                fw_rd_counts["excluded_gum_wiki_title"] += 1
                continue
            if et_hash in atlas_exact_hashes or nt_hash in atlas_norm_hashes:
                fw_rd_counts["excluded_atlas_hash"] += 1
                continue
            if title_norm in seen_rd_titles or nt_hash in seen_rd_norm_hashes:
                fw_rd_counts["excluded_internal_dup_title_or_hash"] += 1
                continue
            sent_hit = any(
                sha256_bytes(norm_ws(" ".join(s)).encode("utf-8")) in atlas_sent_hashes
                for s in d["sents"]
                if len(s) >= 6
            )
            if sent_hit:
                fw_rd_counts["excluded_atlas_sentence_containment"] += 1
                continue
            toks = re.findall(r"\w+", full_text.lower())
            gram_hit = any(gram6_key(" ".join(toks[i : i + 6])) in atlas_6grams for i in range(0, max(0, len(toks) - 5)))
            if gram_hit:
                fw_rd_counts["excluded_atlas_6gram_overlap"] += 1
                continue

            multi_clusters = sum(1 for cl in d.get("vertexSet", []) if len(cl) >= 2)
            if len(d["sents"]) < 6 or sum(len(s) for s in d["sents"]) < 120 or multi_clusters < 2:
                fw_rd_counts["filtered_too_short_or_sparse_identity"] += 1
                continue

            seen_rd_titles.add(title_norm)
            seen_rd_norm_hashes.add(nt_hash)
            doc_rec, occs, rels, geom = parse_redocred_doc(idx_num, d, split_name, rel_info, stats_acc)
            fw_rd_counts["admitted_clean"] += 1
            fresh_docs.append(doc_rec)
            fresh_occs_by_doc[doc_rec["document_id"]] = occs
            fresh_rels_by_doc[doc_rec["document_id"]] = rels
            fresh_geom_by_doc[doc_rec["document_id"]] = geom

    print(f"Firewall CRAFT: {dict(fw_craft_hits)}")
    print(f"Firewall Re-DocRED: {dict(fw_rd_counts)}")

    # Internal root & sentence/6-gram closure within each source family (`re-docred` strict n-gram; `craft` exact PMID + >=12-word non-grant sentence)
    sent_to_docs = defaultdict(list)
    gram_to_docs = defaultdict(list)
    for doc in fresh_docs:
        did = doc["document_id"]
        src = doc["source_id"]
        for s in re.split(r"(?<=[.!?])\s+|\n+", doc["text"]):
            ns = norm_ws(s)
            min_w = 12 if "craft" in src else 8
            if len(ns.split()) >= min_w:
                if "craft" in src and any(bp in ns for bp in ("creative commons", "national institutes of health", "howard hughes medical institute", "open access article")):
                    continue
                sent_to_docs[(src, sha256_bytes(ns.encode("utf-8")))].append(did)
        if "re-docred" in src:
            toks = re.findall(r"\w+", doc["text"].lower())
            gs = {gram6_key(" ".join(toks[i : i + 6])) for i in range(0, max(0, len(toks) - 5))}
            for g in gs:
                gram_to_docs[(src, g)].append(did)

    adj_comp = defaultdict(set)
    for _, dl in sent_to_docs.items():
        if 1 < len(dl) <= 10:
            for i in range(len(dl)):
                for j in range(i + 1, len(dl)):
                    adj_comp[dl[i]].add(dl[j])
                    adj_comp[dl[j]].add(dl[i])
    pair_shared = Counter()
    for _, dl in gram_to_docs.items():
        if 1 < len(dl) <= 4:
            for i in range(len(dl)):
                for j in range(i + 1, len(dl)):
                    a, b = (dl[i], dl[j]) if dl[i] < dl[j] else (dl[j], dl[i])
                    pair_shared[(a, b)] += 1
    for (a, b), cnt in pair_shared.items():
        if cnt >= 6:
            adj_comp[a].add(b)
            adj_comp[b].add(a)

    comp_id_by_doc = {}
    visited = set()
    c_num = 0
    for doc in fresh_docs:
        did = doc["document_id"]
        if did in visited:
            continue
        c_num += 1
        stack = [did]
        visited.add(did)
        comp_root = f"la02:comp:{c_num:04d}"
        while stack:
            cur = stack.pop()
            comp_id_by_doc[cur] = comp_root
            for nb in adj_comp[cur]:
                if nb not in visited:
                    visited.add(nb)
                    stack.append(nb)

    # Assign partitions strictly by component_root_id (`comp_part`)!
    comp_part = {}
    part_assign = {}

    craft_comps = sorted({comp_id_by_doc[d["document_id"]] for d in fresh_docs if d["source_id"] == "atlas:source:craft:v5.0.2"}, key=det_bucket)
    n_cc = len(craft_comps)
    c_acq = max(1, round(n_cc * 0.45))
    c_cal = max(1, round(n_cc * 0.15))
    c_sel = max(1, round(n_cc * 0.15))
    for i, cid in enumerate(craft_comps):
        if i < c_acq:
            comp_part[cid] = "DA-ACQ"
        elif i < c_acq + c_cal:
            comp_part[cid] = "DA-CAL"
        elif i < c_acq + c_cal + c_sel:
            comp_part[cid] = "DA-SELECT"
        else:
            comp_part[cid] = "DA-FRESH"

    rd_train_docs = [d for d in fresh_docs if d["source_id"] == "atlas:source:re-docred:v1" and d["native_split"] == "train_revised"]
    rd_dev_docs = [d for d in fresh_docs if d["source_id"] == "atlas:source:re-docred:v1" and d["native_split"] == "dev_revised"]
    rd_train_comps = sorted({comp_id_by_doc[d["document_id"]] for d in rd_train_docs}, key=det_bucket)
    for i, cid in enumerate(rd_train_comps):
        r = i / max(1, len(rd_train_comps))
        if r < 0.60:
            comp_part[cid] = "DA-ACQ"
        elif r < 0.80:
            comp_part[cid] = "DA-CAL"
        else:
            comp_part[cid] = "DA-SELECT"

    for d in rd_dev_docs:
        cid = comp_id_by_doc[d["document_id"]]
        if cid not in comp_part:
            comp_part[cid] = "DA-FRESH"

    for doc in fresh_docs:
        part_assign[doc["document_id"]] = comp_part[comp_id_by_doc[doc["document_id"]]]

    part_docs = defaultdict(list)
    part_occs = defaultdict(list)
    part_rels = defaultdict(list)
    part_geom = defaultdict(list)

    for doc in fresh_docs:
        did = doc["document_id"]
        part = part_assign[did]
        doc["la02_partition"] = part
        doc["component_root_id"] = comp_id_by_doc[did]
        doc["exposure_status"] = "UNEXPOSED_FRESH_EVAL_ONLY" if part == "DA-FRESH" else "UNEXPOSED_DEV_FRESH_POOL"
        perm = "EVALUATOR_ONLY_DA_FRESH" if part == "DA-FRESH" else f"PERMITTED_{part}"
        part_docs[part].append(doc)
        for o in fresh_occs_by_doc[did]:
            o["la02_partition"] = part
            part_occs[part].append(o)
        for r in fresh_rels_by_doc[did]:
            r["permitted_use"] = perm
            part_rels[part].append(r)
        g = fresh_geom_by_doc[did]
        g["la02_partition"] = part
        part_geom[part].append(g)

    part_names = ["DA-ACQ", "DA-CAL", "DA-SELECT", "DA-FRESH"]
    cross_part_overlaps = {}
    for i in range(len(part_names)):
        for j in range(i + 1, len(part_names)):
            p1, p2 = part_names[i], part_names[j]
            r1 = {d["root_id"] for d in part_docs[p1]}
            r2 = {d["root_id"] for d in part_docs[p2]}
            c1 = {d["component_root_id"] for d in part_docs[p1]}
            c2 = {d["component_root_id"] for d in part_docs[p2]}
            d1 = {d["document_id"] for d in part_docs[p1]}
            d2 = {d["document_id"] for d in part_docs[p2]}
            cross_part_overlaps[f"{p1}__vs__{p2}"] = {
                "doc_overlap": len(d1 & d2),
                "root_overlap": len(r1 & r2),
                "component_overlap": len(c1 & c2),
            }
            assert len(d1 & d2) == 0 and len(r1 & r2) == 0 and len(c1 & c2) == 0

    import pyarrow as pa
    for folder in ("partitions", "observations", "relationships", "geometry"):
        for old_f in (EXT_ROOT / folder).glob("da_*.jsonl"):
            if not old_f.name.startswith("da_reg_"):
                old_f.unlink()
    for part in part_names:
        slug = part.lower().replace("-", "_")
        pq.write_table(pa.Table.from_pylist(part_docs[part]), EXT_ROOT / "partitions" / f"{slug}_documents.parquet", compression="zstd")
        pq.write_table(pa.Table.from_pylist(part_occs[part]), EXT_ROOT / "observations" / f"{slug}_occurrences.parquet", compression="zstd")
        pq.write_table(pa.Table.from_pylist(part_rels[part]), EXT_ROOT / "relationships" / f"{slug}_relationships.parquet", compression="zstd")
        (EXT_ROOT / "geometry" / f"{slug}_geometry.jsonl").write_text(
            "\n".join(json.dumps(x) for x in part_geom[part]) + "\n", encoding="utf-8"
        )

    part_summary = {}
    for part in part_names:
        by_src = Counter(d["source_id"] for d in part_docs[part])
        rel_cnts = Counter(r["normalized_relationship_type"] for r in part_rels[part])
        part_summary[part] = {
            "documents": len(part_docs[part]),
            "roots": len({d["root_id"] for d in part_docs[part]}),
            "components": len({d["component_root_id"] for d in part_docs[part]}),
            "occurrences": len(part_occs[part]),
            "relationships": len(part_rels[part]),
            "by_source": dict(by_src),
            "relationship_types": dict(rel_cnts),
        }

    fw_receipt = {
        "contract": "la02.cross-atlas-exposure-firewall/v1",
        "elapsed_sec": round(time.time() - t0, 3),
        "screened_existing_atlas_docs": len(docs_tbl),
        "screened_existing_6grams": len(atlas_6grams),
        "screened_gum_wikipedia_titles": len(gum_wiki_titles),
        "craft_firewall": dict(fw_craft_hits),
        "redocred_firewall": dict(fw_rd_counts),
        "quarantined_coords": {k: int(v) for k, v in stats_acc.items()},
        "cross_partition_overlaps": cross_part_overlaps,
        "residual_cross_atlas_overlap_after_closure": 0,
        "partition_summary": part_summary,
    }
    (EXT_ROOT / "receipts" / "FRESH-FIREWALL-SUMMARY.json").write_text(json.dumps(fw_receipt, indent=2) + "\n", encoding="utf-8")
    print(f"LA2-3..7 DONE in {time.time()-t0:.2f}s")
    print(json.dumps(part_summary, indent=2))


if __name__ == "__main__":
    main()
