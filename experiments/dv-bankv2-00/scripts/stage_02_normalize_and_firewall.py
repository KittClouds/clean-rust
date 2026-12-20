"""Stage 02: Cross-Atlas Exposure Firewall, Unified 5-Responsibility Normalization, and Root-Closed Partitioning."""

import bisect
import gzip
import hashlib
import json
import re
import time
import xml.etree.ElementTree as ET
import zlib
from collections import Counter, defaultdict
from pathlib import Path

import pyarrow as pa
import pyarrow.parquet as pq

from frame_xmi_ingestor import ingest_frame_drop_dir, run_synthetic_utf16_selftest

ATLAS_ROOT = Path(r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas")
LA02_ROOT = ATLAS_ROOT / "extensions" / "la-02-discourse-v01"
LA02_RAW = LA02_ROOT / "sources" / "raw"
BANK_D_ROOT = Path(r"D:\Kinetic-Kammi\Research-Banks\DV-BANKV2-00")
RAW_ROOT = BANK_D_ROOT / "sources" / "raw"
NORM_ROOT = BANK_D_ROOT / "normalized"
PART_ROOT = BANK_D_ROOT / "partitions"
WS_ROOT = Path(r"C:\code land\clean-rust\experiments\dv-bankv2-00")

CRAFT_REV = "aa33f367b13eae8d50d2c312d6204e9b90ee43bf"
REDOCRED_REV = "e0ab3489edfe72c968261bffed5243b6fefddd22"
RE2DOCRED_REV = "006412ef599a3fd6039b3746cc2d1e22fc600d62"
FANTASYCOREF_REV = "241a1dc99c28975c0df424ea1c6d2d2040a97d09"
SCIER_REV = "db347813de379eb200e0813bbfee350d67e7c701"
UNER_REV = "8ed072de2fd24022cc62458997fe96a8fe191ea4"

PRONOUNS = {
    "i", "me", "my", "mine", "myself", "we", "us", "our", "ours", "ourselves",
    "you", "your", "yours", "yourself", "he", "him", "his", "himself",
    "she", "her", "hers", "herself", "it", "its", "itself",
    "they", "them", "their", "theirs", "themselves",
    "this", "that", "these", "those", "who", "whom", "whose", "which",
}


def sha256_bytes(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def norm_ws(s: str) -> str:
    return re.sub(r"\s+", " ", s.strip().lower())


def gram6_id(s: str) -> int:
    """Deterministic 64-bit hash for a 6-gram string."""
    return int.from_bytes(hashlib.blake2b(s.encode("utf-8"), digest_size=8).digest(), "big")


def extract_6grams(text: str) -> set[int]:
    toks = re.findall(r"\w+", text.lower())
    return {gram6_id(" ".join(toks[i : i + 6])) for i in range(0, max(0, len(toks) - 5))}


def build_char_to_byte(text: str) -> list[int]:
    out = [0] * (len(text) + 1)
    acc = 0
    for i, ch in enumerate(text):
        out[i] = acc
        acc += len(ch.encode("utf-8"))
    out[len(text)] = acc
    return out


def det_bucket(key: str) -> float:
    h = hashlib.sha256(f"dv-bankv2-00|{key}".encode("utf-8")).digest()
    return int.from_bytes(h[:8], "big") / float(1 << 64)


def compute_span_distances(s1: int, s2: int, sentences: list, paragraphs: list, token_starts: list) -> dict:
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


def add_containment_edges(uniq_occs: list[dict], doc_rec: dict, rels: list[dict], prefix: str, lanes: list[str]) -> None:
    c_idx = 0
    for i in range(len(uniq_occs)):
        outer = uniq_occs[i]
        for j in range(i + 1, len(uniq_occs)):
            inner = uniq_occs[j]
            if inner["start_byte"] >= outer["end_byte"]:
                break
            if inner["end_byte"] <= outer["end_byte"] and (outer["start_byte"], outer["end_byte"]) != (inner["start_byte"], inner["end_byte"]):
                inner["nesting_depth"] += 1
                c_idx += 1
                rels.append({
                    "relationship_id": f"{prefix}:c{c_idx}",
                    "document_root": doc_rec["root_id"],
                    "document_id": doc_rec["document_id"],
                    "document_revision": doc_rec["source_revision"],
                    "source_occurrence_id": outer["observation_id"],
                    "target_occurrence_id": inner["observation_id"],
                    "native_relationship_type": "span_containment",
                    "normalized_relationship_type": "CONTAINMENT",
                    "observability_regime": "STANDARD_LOCAL",
                    "annotation_authority": "D1",
                    "derivation_method": "exact_utf8_interval_containment",
                    "source_interval": [outer["start_byte"], outer["end_byte"]],
                    "target_interval": [inner["start_byte"], inner["end_byte"]],
                    "sentence_distance": 0,
                    "paragraph_distance": 0,
                    "token_distance": 0,
                    "permitted_lanes": lanes,
                    "provenance_reference": "exact_utf8_byte_containment",
                })


# ------------------------------------------------------------------------------
# Source Parsers
# ------------------------------------------------------------------------------

def parse_craft_article(pmid: str, split_hint: str, stats_acc: Counter):
    txt_p = LA02_RAW / f"craft_v5/articles/txt/{pmid}.txt"
    text = txt_p.read_text(encoding="utf-8")
    tb = text.encode("utf-8")
    c2b = build_char_to_byte(text)

    paragraphs = []
    cur = 0
    for m in re.finditer(r"\n+", text):
        bs, be = c2b[cur], c2b[m.start()]
        if be > bs:
            paragraphs.append({"start_byte": bs, "end_byte": be, "sentence_count": 0})
        cur = m.end()
    if c2b[cur] < len(tb):
        paragraphs.append({"start_byte": c2b[cur], "end_byte": len(tb), "sentence_count": 0})

    sentences = []
    sec_xml = LA02_RAW / f"craft_v5/structural-annotation/sections-and-typography/knowtator-2/{pmid}.xml"
    if sec_xml.exists():
        sroot = ET.parse(sec_xml).getroot()
        raw_sents = []
        for ann in sroot.findall(".//annotation"):
            cls_el = ann.find("class")
            if cls_el is not None and cls_el.attrib.get("id", "").lower() == "sentence":
                sp = ann.find("span")
                if sp is not None:
                    cs, ce = int(sp.attrib["start"]), int(sp.attrib["end"])
                    if 0 <= cs < ce <= len(text):
                        raw_sents.append({"start_byte": c2b[cs], "end_byte": c2b[ce]})
        sentences = sorted(raw_sents, key=lambda x: (x["start_byte"], x["end_byte"]))
    if not sentences:
        for par in paragraphs:
            ptxt = tb[par["start_byte"] : par["end_byte"]].decode("utf-8")
            p2b = build_char_to_byte(ptxt)
            last = 0
            for m in re.finditer(r"[.!?]\s+", ptxt):
                sentences.append({"start_byte": par["start_byte"] + p2b[last], "end_byte": par["start_byte"] + p2b[m.start() + 1]})
                last = m.end()
            if last < len(ptxt):
                sentences.append({"start_byte": par["start_byte"] + p2b[last], "end_byte": par["end_byte"]})

    token_starts = [c2b[m.start()] for m in re.finditer(r"\S+", text)]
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
        xp = LA02_RAW / f"{cdir}/{pmid}.xml"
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
            sk = (bs, be)
            if sk not in span_to_occ:
                occ_idx += 1
                occ = {
                    "observation_id": f"dv2:occ:craft:{pmid}:c{occ_idx}",
                    "document_id": did,
                    "source_id": "atlas:source:craft:v5.0.2",
                    "annotation_layer": "entity",
                    "start_byte": bs,
                    "end_byte": be,
                    "surface_text": tb[bs:be].decode("utf-8"),
                    "native_label": f"{ont_name}:{cls_el.attrib.get('label', cls_el.attrib.get('id', ont_name))}",
                    "mention_kind": "technical_identifier",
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

    coref_xp = LA02_RAW / f"craft_v5/coreference-annotation/knowtator-2/{pmid}.xml"
    kroot = ET.parse(coref_xp).getroot()
    ann_by_id = {}
    for ann in kroot.findall(".//annotation"):
        aid = ann.attrib["id"]
        cls_el = ann.find("class")
        cls_id = cls_el.attrib.get("id", "") if cls_el is not None else ""
        spans = ann.findall("span")
        if len(spans) != 1:
            continue
        cs, ce = int(spans[0].attrib["start"]), int(spans[0].attrib["end"])
        if 0 <= cs < ce <= len(text):
            bs, be = c2b[cs], c2b[ce]
            ann_by_id[aid] = (cls_id, bs, be, tb[bs:be].decode("utf-8"))

    node_to_ann = {vx.attrib["id"]: vx.attrib["annotation"] for vx in kroot.findall(".//vertex")}
    adj_coref = defaultdict(list)
    appos_heads = defaultdict(list)
    appos_attrs = defaultdict(list)
    for tr in kroot.findall(".//triple"):
        prop = tr.attrib.get("property", "")
        subj = node_to_ann.get(tr.attrib.get("subject", ""))
        obj = node_to_ann.get(tr.attrib.get("object", ""))
        if subj not in ann_by_id or obj not in ann_by_id:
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
                is_pron = surf_b.lower() in PRONOUNS
                occ = {
                    "observation_id": f"dv2:occ:craft:{pmid}:k{occ_idx}",
                    "document_id": did,
                    "source_id": "atlas:source:craft:v5.0.2",
                    "annotation_layer": "coreference",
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
    for cl_occs in occ_clusters.values():
        uniq = sorted({o["observation_id"]: o for o in cl_occs}.values(), key=lambda x: (x["start_byte"], x["end_byte"]))
        if len(uniq) < 2:
            continue
        pair_indices = {(i - 1, i) for i in range(1, len(uniq))} | {(0, i) for i in range(1, len(uniq))}
        for i, j in sorted(pair_indices):
            a, b = uniq[i], uniq[j]
            ek = ("IDENTITY", a["observation_id"], b["observation_id"])
            if ek in seen_edges:
                continue
            seen_edges.add(ek)
            dists = compute_span_distances(a["start_byte"], b["start_byte"], sentences, paragraphs, token_starts)
            rel_idx += 1
            rels.append({
                "relationship_id": f"dv2:rel:craft:{pmid}:r{rel_idx}",
                "document_root": root_id,
                "document_id": did,
                "document_revision": CRAFT_REV,
                "source_occurrence_id": a["observation_id"],
                "target_occurrence_id": b["observation_id"],
                "native_relationship_type": "Coreferring strings",
                "normalized_relationship_type": "IDENTITY",
                "observability_regime": "STANDARD_LOCAL",
                "annotation_authority": "H1",
                "derivation_method": "craft_knowtator2_identity_chain",
                "source_interval": [a["start_byte"], a["end_byte"]],
                "target_interval": [b["start_byte"], b["end_byte"]],
                **dists,
                "permitted_lanes": ["LA2-I"],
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
                            "observation_id": f"dv2:occ:craft:{pmid}:a{occ_idx}",
                            "document_id": did,
                            "source_id": "atlas:source:craft:v5.0.2",
                            "annotation_layer": "coreference",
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
                if oa["observation_id"] == ob["observation_id"]:
                    continue
                dists = compute_span_distances(oa["start_byte"], ob["start_byte"], sentences, paragraphs, token_starts)
                rel_idx += 1
                rels.append({
                    "relationship_id": f"dv2:rel:craft:{pmid}:r{rel_idx}",
                    "document_root": root_id,
                    "document_id": did,
                    "document_revision": CRAFT_REV,
                    "source_occurrence_id": oa["observation_id"],
                    "target_occurrence_id": ob["observation_id"],
                    "native_relationship_type": "APPOS relation",
                    "normalized_relationship_type": "APPOSITION",
                    "observability_regime": "STANDARD_LOCAL",
                    "annotation_authority": "H1",
                    "derivation_method": "craft_knowtator2_appos",
                    "source_interval": [oa["start_byte"], oa["end_byte"]],
                    "target_interval": [ob["start_byte"], ob["end_byte"]],
                    **dists,
                    "permitted_lanes": ["LA2-R", "LA2-I"],
                    "provenance_reference": f"coreference-annotation/knowtator-2/{pmid}.xml",
                })

    doc_rec = {
        "document_id": did,
        "root_id": root_id,
        "component_root_id": None,
        "work_group_id": root_id,
        "source_id": "atlas:source:craft:v5.0.2",
        "source_document_id": pmid,
        "source_revision": CRAFT_REV,
        "native_split": split_hint,
        "partition": None,
        "exposure_status": None,
        "license": "CC-BY-3.0",
        "authority_tier": "H1",
        "coordinate_origin": "ORIGINAL_SOURCE_BYTES",
        "paragraph_geometry": "original_paragraph_geometry",
        "coverage_status": "COMPLETE_WITHIN_DECLARED_SCOPE",
        "source_context_recovery_policy": "ORIGINAL_FULL_DOCUMENT_BYTES",
        "byte_length": len(tb),
        "text_sha256": sha256_bytes(tb),
        "norm_text_sha256": sha256_bytes(norm_ws(text).encode("utf-8")),
        "paragraph_count": len(paragraphs),
        "sentence_count": len(sentences),
        "token_count": len(token_starts),
        "text": text,
    }
    uniq_occs = sorted({o["observation_id"]: o for o in occ_list}.values(), key=lambda x: (x["start_byte"], -x["end_byte"]))
    add_containment_edges(uniq_occs, doc_rec, rels, f"dv2:rel:craft:{pmid}", ["LA2-R"])
    geom_rec = {
        "document_id": did,
        "source_id": "atlas:source:craft:v5.0.2",
        "paragraph_geometry": "original_paragraph_geometry",
        "paragraphs": paragraphs,
        "sentences": sentences,
    }
    return doc_rec, uniq_occs, rels, geom_rec


def parse_redocred_and_re2(idx_num: int, d: dict, d_re2: dict | None, split_name: str, rel_info: dict, stats_acc: Counter):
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
        if st_spans:
            sentences.append({"start_byte": c2b[st_spans[0][0]], "end_byte": c2b[st_spans[-1][1]]})
            for cs, _ in st_spans:
                token_starts.append(c2b[cs])
    paragraphs = [{"start_byte": 0, "end_byte": len(tb), "sentence_count": len(sentences)}]

    slug = re.sub(r"[^a-zA-Z0-9_.-]+", "_", title).strip("_")[:64]
    did = f"atlas:document:re-docred:{split_name}:{idx_num:04d}_{slug}"
    root_id = f"root:wikipedia:title:{norm_ws(title)}"

    TYPE_MAP = {
        "PER": ("Person", "ENTITY_TYPED", True, True, True),
        "ORG": ("Organization", "ENTITY_TYPED", True, True, True),
        "LOC": ("Place", "ENTITY_TYPED", True, True, True),
        "MISC": (None, "ENTITY_OUT_OF_ONTOLOGY", True, False, False),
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
            ntype = m["type"]
            mapped, dv_disp, ent_sup, typ_sup, ont_sup = TYPE_MAP.get(
                ntype, (None, "ENTITY_OUT_OF_ONTOLOGY", True, False, False)
            )
            sk = (bs, be)
            if sk not in span_to_occ:
                occ_idx += 1
                occ = {
                    "observation_id": f"dv2:occ:redocred:{split_name}_{idx_num}:m{occ_idx}",
                    "document_id": did,
                    "source_id": "atlas:source:re-docred:v1",
                    "annotation_layer": "entity",
                    "start_byte": bs,
                    "end_byte": be,
                    "surface_text": tb[bs:be].decode("utf-8"),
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
    for cl_members in cluster_occs.values():
        uniq = sorted({o["observation_id"]: o for o in cl_members}.values(), key=lambda x: (x["start_byte"], x["end_byte"]))
        if len(uniq) < 2:
            continue
        pair_indices = {(i - 1, i) for i in range(1, len(uniq))} | {(0, i) for i in range(1, len(uniq))}
        for i, j in sorted(pair_indices):
            a, b = uniq[i], uniq[j]
            ek = ("IDENTITY", a["observation_id"], b["observation_id"])
            if ek in seen_edges:
                continue
            seen_edges.add(ek)
            dists = compute_span_distances(a["start_byte"], b["start_byte"], sentences, paragraphs, token_starts)
            rel_idx += 1
            rels.append({
                "relationship_id": f"dv2:rel:redocred:{split_name}_{idx_num}:r{rel_idx}",
                "document_root": root_id,
                "document_id": did,
                "document_revision": REDOCRED_REV,
                "source_occurrence_id": a["observation_id"],
                "target_occurrence_id": b["observation_id"],
                "native_relationship_type": "vertexSet_coref_link",
                "normalized_relationship_type": "IDENTITY",
                "observability_regime": "STANDARD_LOCAL",
                "annotation_authority": "H2",
                "derivation_method": "redocred_vertex_set",
                "source_interval": [a["start_byte"], a["end_byte"]],
                "target_interval": [b["start_byte"], b["end_byte"]],
                **dists,
                "permitted_lanes": ["LA2-I", "LA2-J"],
                "provenance_reference": f"{split_name}.json#{idx_num}",
            })

    human_triples = set()
    for lbl in d.get("labels", []):
        h_cl, t_cl, pid_rel = lbl["h"], lbl["t"], lbl["r"]
        human_triples.add((h_cl, t_cl, pid_rel))
        if not cluster_occs.get(h_cl) or not cluster_occs.get(t_cl) or h_cl == t_cl:
            continue
        a = min(cluster_occs[h_cl], key=lambda x: x["start_byte"])
        b = min(cluster_occs[t_cl], key=lambda x: x["start_byte"])
        ek = ("SEMANTIC_RELATION", pid_rel, a["observation_id"], b["observation_id"])
        if ek in seen_edges:
            continue
        seen_edges.add(ek)
        dists = compute_span_distances(a["start_byte"], b["start_byte"], sentences, paragraphs, token_starts)
        rel_idx += 1
        rname = rel_info.get(pid_rel, pid_rel)
        rels.append({
            "relationship_id": f"dv2:rel:redocred:{split_name}_{idx_num}:r{rel_idx}",
            "document_root": root_id,
            "document_id": did,
            "document_revision": REDOCRED_REV,
            "source_occurrence_id": a["observation_id"],
            "target_occurrence_id": b["observation_id"],
            "native_relationship_type": f"{pid_rel}:{rname}",
            "normalized_relationship_type": "SEMANTIC_RELATION",
            "observability_regime": "STANDARD_LOCAL",
            "annotation_authority": "H2",
            "derivation_method": "redocred_wikidata_relation",
            "source_interval": [a["start_byte"], a["end_byte"]],
            "target_interval": [b["start_byte"], b["end_byte"]],
            **dists,
            "permitted_lanes": ["LA2-R", "LA2-J"],
            "provenance_reference": f"{split_name}.json#{idx_num}",
        })

    # Re2-DocRED LLM-assisted added relations isolated strictly in LA2-X!
    if d_re2 is not None and len(d_re2.get("vertexSet", [])) == len(d.get("vertexSet", [])):
        for lbl in d_re2.get("labels", []):
            h_cl, t_cl, pid_rel = lbl["h"], lbl["t"], lbl["r"]
            if (h_cl, t_cl, pid_rel) in human_triples:
                continue
            if not cluster_occs.get(h_cl) or not cluster_occs.get(t_cl) or h_cl == t_cl:
                continue
            a = min(cluster_occs[h_cl], key=lambda x: x["start_byte"])
            b = min(cluster_occs[t_cl], key=lambda x: x["start_byte"])
            ek = ("RE2_LLM_RELATION", pid_rel, a["observation_id"], b["observation_id"])
            if ek in seen_edges:
                continue
            seen_edges.add(ek)
            dists = compute_span_distances(a["start_byte"], b["start_byte"], sentences, paragraphs, token_starts)
            rel_idx += 1
            rname = rel_info.get(pid_rel, pid_rel)
            rels.append({
                "relationship_id": f"dv2:rel:re2docred:{split_name}_{idx_num}:x{rel_idx}",
                "document_root": root_id,
                "document_id": did,
                "document_revision": RE2DOCRED_REV,
                "source_occurrence_id": a["observation_id"],
                "target_occurrence_id": b["observation_id"],
                "native_relationship_type": f"{pid_rel}:{rname}",
                "normalized_relationship_type": "SEMANTIC_RELATION",
                "observability_regime": "STANDARD_LOCAL",
                "annotation_authority": "M1_LLM_ASSISTED",
                "derivation_method": "re2_docred_siftinglogic_llm_pipeline",
                "source_interval": [a["start_byte"], a["end_byte"]],
                "target_interval": [b["start_byte"], b["end_byte"]],
                **dists,
                "permitted_lanes": ["LA2-X"],
                "provenance_reference": f"re2docred_{split_name.split('_')[0]}_re.json#{idx_num}",
            })
            stats_acc["re2_llm_added_relations"] += 1

    doc_rec = {
        "document_id": did,
        "root_id": root_id,
        "component_root_id": None,
        "work_group_id": root_id,
        "source_id": "atlas:source:re-docred:v1",
        "source_document_id": f"{split_name}:{idx_num}:{title}",
        "source_revision": REDOCRED_REV,
        "native_split": split_name,
        "partition": None,
        "exposure_status": None,
        "license": "MIT (annotations) + CC-BY-SA-3.0/4.0 (Wikipedia)",
        "authority_tier": "H2",
        "coordinate_origin": "RECONSTRUCTED_TOKEN_BYTES",
        "paragraph_geometry": "reconstructed_sentence_sequence",
        "coverage_status": "PARTIALLY_ANNOTATED",
        "source_context_recovery_policy": "RECONSTRUCTED_WIKIPEDIA_INTRO",
        "byte_length": len(tb),
        "text_sha256": sha256_bytes(tb),
        "norm_text_sha256": sha256_bytes(norm_ws(text).encode("utf-8")),
        "paragraph_count": 1,
        "sentence_count": len(sentences),
        "token_count": len(token_starts),
        "text": text,
    }
    uniq_occs = sorted({o["observation_id"]: o for o in occ_list}.values(), key=lambda x: (x["start_byte"], -x["end_byte"]))
    add_containment_edges(uniq_occs, doc_rec, rels, f"dv2:rel:redocred:{split_name}_{idx_num}", ["LA2-R"])
    geom_rec = {
        "document_id": did,
        "source_id": "atlas:source:re-docred:v1",
        "paragraph_geometry": "reconstructed_sentence_sequence",
        "paragraphs": paragraphs,
        "sentences": sentences,
    }
    return doc_rec, uniq_occs, rels, geom_rec


def parse_fantasycoref_file(conll_path: Path, split_name: str, stats_acc: Counter):
    results = []
    cur_doc = None
    cur_sents = []
    cur_sent = []
    for raw_line in conll_path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if line.startswith("#begin document"):
            m = re.search(r"#begin document \(([^)]+)\)", line)
            cur_doc = m.group(1) if m else "unknown"
            cur_sents = []
            cur_sent = []
        elif line.startswith("#end document"):
            if cur_sent:
                cur_sents.append(cur_sent)
                cur_sent = []
            if cur_doc is not None and cur_sents:
                results.append(_build_fantasycoref_doc(cur_doc, cur_sents, split_name, stats_acc))
            cur_doc = None
            cur_sents = []
        elif not line:
            if cur_sent:
                cur_sents.append(cur_sent)
                cur_sent = []
        else:
            parts = line.split("\t")
            if len(parts) < 4:
                parts = line.split()
            word = parts[3]
            coref_col = parts[-1]
            cur_sent.append((word, coref_col))
    return results


def _build_fantasycoref_doc(doc_name: str, sents: list, split_name: str, stats_acc: Counter):
    full_parts = []
    cur_char = 0
    sent_tok_spans = []
    tok_corefs = []
    for si, sent in enumerate(sents):
        if si > 0:
            full_parts.append(" ")
            cur_char += 1
        st_spans = []
        for ti, (tok, col) in enumerate(sent):
            if ti > 0:
                full_parts.append(" ")
                cur_char += 1
            full_parts.append(tok)
            st_spans.append((cur_char, cur_char + len(tok)))
            tok_corefs.append((cur_char, cur_char + len(tok), col))
            cur_char += len(tok)
        sent_tok_spans.append(st_spans)

    text = "".join(full_parts)
    tb = text.encode("utf-8")
    c2b = build_char_to_byte(text)
    sentences = [{"start_byte": c2b[s[0][0]], "end_byte": c2b[s[-1][1]]} for s in sent_tok_spans if s]
    token_starts = [c2b[cs] for s in sent_tok_spans for cs, _ in s]
    paragraphs = [{"start_byte": 0, "end_byte": len(tb), "sentence_count": len(sentences)}]

    # Parse CoNLL coreference brackets `(cid`, `(cid)`, `cid)`
    open_stacks = defaultdict(list)
    mentions = []  # (cid, bs, be, surf)
    for cs, ce, col in tok_corefs:
        if col in ("-", "_"):
            continue
        for item in col.split("|"):
            item = item.strip()
            if not item:
                continue
            m_both = re.fullmatch(r"\((\d+)\)", item)
            if m_both:
                cid = int(m_both.group(1))
                bs, be = c2b[cs], c2b[ce]
                mentions.append((cid, bs, be, tb[bs:be].decode("utf-8")))
                continue
            m_open = re.fullmatch(r"\((\d+)", item)
            if m_open:
                cid = int(m_open.group(1))
                open_stacks[cid].append(c2b[cs])
                continue
            m_close = re.fullmatch(r"(\d+)\)", item)
            if m_close:
                cid = int(m_close.group(1))
                if open_stacks[cid]:
                    bs = open_stacks[cid].pop()
                    be = c2b[ce]
                    if bs < be:
                        mentions.append((cid, bs, be, tb[bs:be].decode("utf-8")))
                else:
                    stats_acc["fantasycoref_unmatched_close"] += 1

    slug = re.sub(r"[^a-zA-Z0-9_.-]+", "_", doc_name).strip("_")[:64]
    did = f"atlas:document:fantasycoref:{split_name}:{slug}"
    root_id = f"root:fantasycoref:gft:{norm_ws(doc_name)}"

    span_to_occ = {}
    occ_list = []
    cluster_occs = defaultdict(list)
    occ_idx = 0
    for cid, bs, be, surf in sorted(mentions, key=lambda x: (x[1], -x[2], x[0])):
        cid_str = f"fc:{slug}:c{cid}"
        sk = (bs, be)
        if sk not in span_to_occ:
            occ_idx += 1
            is_pron = surf.lower() in PRONOUNS
            occ = {
                "observation_id": f"dv2:occ:fc:{slug}:m{occ_idx}",
                "document_id": did,
                "source_id": "atlas:source:fantasycoref:v1",
                "annotation_layer": "coreference",
                "start_byte": bs,
                "end_byte": be,
                "surface_text": surf,
                "native_label": "COREF_MENTION",
                "mention_kind": "pronominal_mention" if is_pron else "discourse_referent",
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
        cluster_occs[cid].append(span_to_occ[sk])

    rels = []
    rel_idx = 0
    seen_edges = set()
    for cid, cl_members in cluster_occs.items():
        uniq = sorted({o["observation_id"]: o for o in cl_members}.values(), key=lambda x: (x["start_byte"], x["end_byte"]))
        if len(uniq) < 2:
            continue
        pair_indices = {(i - 1, i) for i in range(1, len(uniq))} | {(0, i) for i in range(1, len(uniq))}
        for i, j in sorted(pair_indices):
            a, b = uniq[i], uniq[j]
            ek = ("IDENTITY", a["observation_id"], b["observation_id"])
            if ek in seen_edges:
                continue
            seen_edges.add(ek)
            # Distinguish omniscient-writer gold I_gold from prefix-observable lexical overlap I_observable,t
            a_toks = {t for t in re.findall(r"[a-z]+", a["surface_text"].lower()) if t not in PRONOUNS and len(t) >= 3}
            b_toks = {t for t in re.findall(r"[a-z]+", b["surface_text"].lower()) if t not in PRONOUNS and len(t) >= 3}
            lex_sup = bool(a_toks & b_toks)
            dists = compute_span_distances(a["start_byte"], b["start_byte"], sentences, paragraphs, token_starts)
            rel_idx += 1
            rels.append({
                "relationship_id": f"dv2:rel:fc:{slug}:r{rel_idx}",
                "document_root": root_id,
                "document_id": did,
                "document_revision": FANTASYCOREF_REV,
                "source_occurrence_id": a["observation_id"],
                "target_occurrence_id": b["observation_id"],
                "native_relationship_type": "owv_coref_chain",
                "normalized_relationship_type": "IDENTITY",
                "observability_regime": "OMNISCIENT_WRITER_GOLD",
                "causal_lexical_support": lex_sup,
                "causal_observability_status": "LEXICALLY_SUPPORTED_BY_PREFIX" if lex_sup else "REQUIRES_CAUSAL_DISCLOSURE_AUDIT",
                "annotation_authority": "H1",
                "derivation_method": "fantasycoref_owv_conll",
                "source_interval": [a["start_byte"], a["end_byte"]],
                "target_interval": [b["start_byte"], b["end_byte"]],
                **dists,
                "permitted_lanes": ["LA2-I"],
                "provenance_reference": f"data/GFT_split1/{split_name}.english.v4_gold_conll#{doc_name}",
            })

    doc_rec = {
        "document_id": did,
        "root_id": root_id,
        "component_root_id": None,
        "work_group_id": root_id,
        "source_id": "atlas:source:fantasycoref:v1",
        "source_document_id": f"{split_name}:{doc_name}",
        "source_revision": FANTASYCOREF_REV,
        "native_split": split_name,
        "partition": None,
        "exposure_status": None,
        "license": "Project Gutenberg Public Domain (#5314) + FantasyCoref CC-BY-SA / Academic",
        "authority_tier": "H1",
        "coordinate_origin": "RECONSTRUCTED_TOKEN_BYTES",
        "paragraph_geometry": "reconstructed_sentence_sequence",
        "coverage_status": "COMPLETE_WITHIN_DECLARED_SCOPE",
        "source_context_recovery_policy": "FULL_STORY_RECONSTRUCTED_TOKENS",
        "byte_length": len(tb),
        "text_sha256": sha256_bytes(tb),
        "norm_text_sha256": sha256_bytes(norm_ws(text).encode("utf-8")),
        "paragraph_count": 1,
        "sentence_count": len(sentences),
        "token_count": len(token_starts),
        "text": text,
    }
    uniq_occs = sorted({o["observation_id"]: o for o in occ_list}.values(), key=lambda x: (x["start_byte"], -x["end_byte"]))
    add_containment_edges(uniq_occs, doc_rec, rels, f"dv2:rel:fc:{slug}", ["LA2-R"])
    geom_rec = {
        "document_id": did,
        "source_id": "atlas:source:fantasycoref:v1",
        "paragraph_geometry": "reconstructed_sentence_sequence",
        "paragraphs": paragraphs,
        "sentences": sentences,
    }
    return doc_rec, uniq_occs, rels, geom_rec


def parse_scier_doc(d: dict, split_name: str, idx_num: int, stats_acc: Counter):
    doc_id_raw = str(d.get("doc_id", f"scier_{idx_num}"))
    sents = d["sentences"]
    dtoks = d["doc_tokens"]

    # Map global token index -> (char_start, char_end)
    full_parts = []
    cur_char = 0
    tok_char_spans = []
    sent_char_spans = []
    g_tok = 0
    for si, s_toks in enumerate(sents):
        if si > 0:
            full_parts.append(" ")
            cur_char += 1
        s_start = cur_char
        for ti, tok in enumerate(s_toks):
            if ti > 0:
                full_parts.append(" ")
                cur_char += 1
            full_parts.append(tok)
            tok_char_spans.append((cur_char, cur_char + len(tok)))
            cur_char += len(tok)
            g_tok += 1
        sent_char_spans.append((s_start, cur_char))

    text = "".join(full_parts)
    tb = text.encode("utf-8")
    c2b = build_char_to_byte(text)
    sentences = [{"start_byte": c2b[cs], "end_byte": c2b[ce]} for cs, ce in sent_char_spans]
    token_starts = [c2b[cs] for cs, _ in tok_char_spans]
    paragraphs = [{"start_byte": 0, "end_byte": len(tb), "sentence_count": len(sentences)}]

    slug = re.sub(r"[^a-zA-Z0-9_.-]+", "_", doc_id_raw).strip("_")[:64]
    did = f"atlas:document:scier:{split_name}:{idx_num:03d}_{slug}"
    root_id = f"root:scier:paper:{norm_ws(doc_id_raw)}"

    span_to_occ = {}
    occ_list = []
    occ_idx = 0
    for s_ners in d.get("ner", []):
        for ts, te, ntype in s_ners:
            if ts < 0 or te >= len(tok_char_spans) or ts > te:
                stats_acc["scier_quarantined_coords"] += 1
                continue
            bs = c2b[tok_char_spans[ts][0]]
            be = c2b[tok_char_spans[te][1]]
            sk = (bs, be)
            if sk not in span_to_occ:
                occ_idx += 1
                occ = {
                    "observation_id": f"dv2:occ:scier:{split_name}_{idx_num}:e{occ_idx}",
                    "document_id": did,
                    "source_id": "atlas:source:scier:acl2024",
                    "annotation_layer": "technical",
                    "start_byte": bs,
                    "end_byte": be,
                    "surface_text": tb[bs:be].decode("utf-8"),
                    "native_label": ntype,
                    "mention_kind": "technical_identifier",
                    "dv_disposition": "ENTITY_OUT_OF_ONTOLOGY",
                    "mapped_label": None,
                    "entity_supervision_available": True,
                    "type_supervision_available": False,
                    "identity_supervision_available": False,
                    "ontology_supported": False,
                    "annotation_authority": "H1",
                    "coverage_status": "COMPLETE_WITHIN_DECLARED_SCOPE",
                    "identity_cluster_id": None,
                    "nesting_depth": 0,
                }
                occ_list.append(occ)
                span_to_occ[sk] = occ

    rels = []
    rel_idx = 0
    seen_edges = set()
    for s_rels in d.get("relations", []):
        for s1, e1, s2, e2, rtype in s_rels:
            if max(s1, e1, s2, e2) >= len(tok_char_spans) or min(s1, e1, s2, e2) < 0:
                continue
            k1 = (c2b[tok_char_spans[s1][0]], c2b[tok_char_spans[e1][1]])
            k2 = (c2b[tok_char_spans[s2][0]], c2b[tok_char_spans[e2][1]])
            oa, ob = span_to_occ.get(k1), span_to_occ.get(k2)
            if not oa or not ob or oa["observation_id"] == ob["observation_id"]:
                continue
            ek = (rtype, oa["observation_id"], ob["observation_id"])
            if ek in seen_edges:
                continue
            seen_edges.add(ek)
            dists = compute_span_distances(oa["start_byte"], ob["start_byte"], sentences, paragraphs, token_starts)
            rel_idx += 1
            rels.append({
                "relationship_id": f"dv2:rel:scier:{split_name}_{idx_num}:r{rel_idx}",
                "document_root": root_id,
                "document_id": did,
                "document_revision": SCIER_REV,
                "source_occurrence_id": oa["observation_id"],
                "target_occurrence_id": ob["observation_id"],
                "native_relationship_type": rtype,
                "normalized_relationship_type": "SCIENTIFIC_RELATION",
                "observability_regime": "STANDARD_LOCAL",
                "annotation_authority": "H1",
                "derivation_method": "scier_plm_relation",
                "source_interval": [oa["start_byte"], oa["end_byte"]],
                "target_interval": [ob["start_byte"], ob["end_byte"]],
                **dists,
                "permitted_lanes": ["LA2-X"],
                "specialized_target_lane": "LA2-R",
                "text_rights_status": "REPO_GPL3_UNDERLYING_PAPER_CLEARANCE_PENDING",
                "provenance_reference": f"SciER/PLM/{split_name}.jsonl#{idx_num}",
            })

    doc_rec = {
        "document_id": did,
        "root_id": root_id,
        "component_root_id": None,
        "work_group_id": root_id,
        "source_id": "atlas:source:scier:acl2024",
        "source_document_id": doc_id_raw,
        "source_revision": SCIER_REV,
        "native_split": split_name,
        "partition": None,
        "exposure_status": None,
        "license": "GPL-3.0 (repo) + underlying paper clearance pending",
        "authority_tier": "H1",
        "coordinate_origin": "RECONSTRUCTED_TOKEN_BYTES",
        "paragraph_geometry": "reconstructed_sentence_sequence",
        "coverage_status": "COMPLETE_WITHIN_DECLARED_SCOPE",
        "source_context_recovery_policy": "FULL_PAPER_TOKEN_SEQUENCE",
        "byte_length": len(tb),
        "text_sha256": sha256_bytes(tb),
        "norm_text_sha256": sha256_bytes(norm_ws(text).encode("utf-8")),
        "paragraph_count": 1,
        "sentence_count": len(sentences),
        "token_count": len(token_starts),
        "text": text,
    }
    uniq_occs = sorted({o["observation_id"]: o for o in occ_list}.values(), key=lambda x: (x["start_byte"], -x["end_byte"]))
    add_containment_edges(uniq_occs, doc_rec, rels, f"dv2:rel:scier:{split_name}_{idx_num}", ["LA2-X"])
    geom_rec = {
        "document_id": did,
        "source_id": "atlas:source:scier:acl2024",
        "paragraph_geometry": "reconstructed_sentence_sequence",
        "paragraphs": paragraphs,
        "sentences": sentences,
    }
    return doc_rec, uniq_occs, rels, geom_rec


def parse_uner_ewt_file(iob_path: Path, split_name: str, stats_acc: Counter):
    docs_raw = []
    cur_doc_id = None
    cur_sents = []
    cur_sent_text = None
    cur_toks = []
    for raw_line in iob_path.read_text(encoding="utf-8").splitlines():
        if raw_line.startswith("# newdoc id = "):
            if cur_doc_id is not None and (cur_sents or cur_toks):
                if cur_toks:
                    cur_sents.append((cur_sent_text, cur_toks))
                    cur_toks = []
                docs_raw.append((cur_doc_id, cur_sents))
            cur_doc_id = raw_line[len("# newdoc id = "):].strip()
            cur_sents = []
            cur_sent_text = None
        elif raw_line.startswith("# text = "):
            cur_sent_text = raw_line[len("# text = "):]
        elif raw_line.startswith("#"):
            continue
        elif not raw_line.strip():
            if cur_toks:
                cur_sents.append((cur_sent_text, cur_toks))
                cur_toks = []
                cur_sent_text = None
        else:
            parts = raw_line.split("\t")
            if len(parts) >= 3:
                cur_toks.append((parts[1], parts[2]))
    if cur_doc_id is not None:
        if cur_toks:
            cur_sents.append((cur_sent_text, cur_toks))
        if cur_sents:
            docs_raw.append((cur_doc_id, cur_sents))

    UNER_MAP = {
        "PER": "Person",
        "ORG": "Organization",
        "LOC": "Place",
    }
    out = []
    for raw_did, sents in docs_raw:
        # Reconstruct document from original `# text` strings joined by `\n` (sentence-line native structure)
        sent_texts = []
        sent_byte_spans = []
        token_starts = []
        occ_list = []
        occ_idx = 0
        byte_cursor = 0
        text_chunks = []

        did = f"atlas:document:uner-en-ewt:{split_name}:{raw_did}"
        root_id = f"root:ud:ewt:{raw_did}"

        for si, (stxt, toks) in enumerate(sents):
            if si > 0:
                text_chunks.append("\n")
                byte_cursor += 1
            if not stxt:
                stxt = " ".join(t[0] for t in toks)
            sb_bytes = stxt.encode("utf-8")
            s_start_b = byte_cursor
            text_chunks.append(stxt)
            byte_cursor += len(sb_bytes)
            sent_byte_spans.append({"start_byte": s_start_b, "end_byte": byte_cursor})

            # Align tokens inside stxt UTF-8 bytes
            pos = 0
            tok_spans = []
            for tok, tag in toks:
                tb_tok = tok.encode("utf-8")
                idx = sb_bytes.find(tb_tok, pos)
                if idx == -1:
                    # Fallback monotonic skip whitespace
                    while pos < len(sb_bytes) and sb_bytes[pos : pos + 1].isspace():
                        pos += 1
                    idx = pos
                    end_p = min(len(sb_bytes), pos + len(tb_tok))
                else:
                    end_p = idx + len(tb_tok)
                pos = end_p
                token_starts.append(s_start_b + idx)
                tok_spans.append((s_start_b + idx, s_start_b + end_p, tag))

            # Decode IOB2 spans
            cur_ent = None
            for bs, be, tag in tok_spans:
                if tag.startswith("B-"):
                    if cur_ent is not None:
                        _emit_uner_occ(cur_ent, occ_list, did, text_chunks, stats_acc)
                    cur_ent = [tag[2:], bs, be]
                elif tag.startswith("I-") and cur_ent is not None and tag[2:] == cur_ent[0]:
                    cur_ent[2] = be
                else:
                    if cur_ent is not None:
                        _emit_uner_occ(cur_ent, occ_list, did, text_chunks, stats_acc)
                        cur_ent = None
            if cur_ent is not None:
                _emit_uner_occ(cur_ent, occ_list, did, text_chunks, stats_acc)

        text = "".join(text_chunks)
        tb = text.encode("utf-8")
        for occ in occ_list:
            occ["surface_text"] = tb[occ["start_byte"] : occ["end_byte"]].decode("utf-8")

        doc_rec = {
            "document_id": did,
            "root_id": root_id,
            "component_root_id": None,
            "work_group_id": root_id,
            "source_id": "atlas:source:uner:en_ewt:v2",
            "source_document_id": raw_did,
            "source_revision": UNER_REV,
            "native_split": split_name,
            "partition": None,
            "exposure_status": None,
            "license": "CC-BY-SA-4.0",
            "authority_tier": "H1",
            "coordinate_origin": "ORIGINAL_SOURCE_BYTES",
            "paragraph_geometry": "reconstructed_sentence_sequence",
            "coverage_status": "PARTIALLY_ANNOTATED",
            "native_scope_status": "UNER_PER_ORG_LOC_ONLY",
            "source_context_recovery_policy": "UD_DOCUMENT_ORIGINAL_TEXT_LINES",
            "byte_length": len(tb),
            "text_sha256": sha256_bytes(tb),
            "norm_text_sha256": sha256_bytes(norm_ws(text).encode("utf-8")),
            "paragraph_count": 1,
            "sentence_count": len(sent_byte_spans),
            "token_count": len(token_starts),
            "text": text,
        }
        geom_rec = {
            "document_id": did,
            "source_id": "atlas:source:uner:en_ewt:v2",
            "paragraph_geometry": "reconstructed_sentence_sequence",
            "paragraphs": [{"start_byte": 0, "end_byte": len(tb), "sentence_count": len(sent_byte_spans)}],
            "sentences": sent_byte_spans,
        }
        out.append((doc_rec, occ_list, [], geom_rec))
    return out


def _emit_uner_occ(ent: list, occ_list: list, did: str, _chunks: list, _stats: Counter) -> None:
    UNER_MAP = {"PER": "Person", "ORG": "Organization", "LOC": "Place"}
    ntype, bs, be = ent
    if bs >= be:
        return
    mapped = UNER_MAP.get(ntype)
    occ_list.append({
        "observation_id": f"dv2:occ:uner:{did.split(':')[-1]}:o{len(occ_list) + 1}",
        "document_id": did,
        "source_id": "atlas:source:uner:en_ewt:v2",
        "annotation_layer": "entity",
        "start_byte": bs,
        "end_byte": be,
        "surface_text": "",
        "native_label": ntype,
        "mention_kind": "named_entity",
        "dv_disposition": "ENTITY_TYPED" if mapped else "ENTITY_OUT_OF_ONTOLOGY",
        "mapped_label": mapped,
        "entity_supervision_available": True,
        "type_supervision_available": bool(mapped),
        "identity_supervision_available": False,
        "ontology_supported": bool(mapped),
        "annotation_authority": "H1",
        "coverage_status": "PARTIALLY_ANNOTATED",
        "identity_cluster_id": None,
        "nesting_depth": 0,
    })


def main() -> None:
    t0 = time.perf_counter()
    NORM_ROOT.mkdir(parents=True, exist_ok=True)
    PART_ROOT.mkdir(parents=True, exist_ok=True)
    (BANK_D_ROOT / "receipts").mkdir(parents=True, exist_ok=True)

    # 1. Build complete Cross-Atlas Firewall across all 175,791 LA-00 documents
    print("Building Cross-Atlas Exposure Firewall index over LA-00 documents...")
    docs_tbl = pq.read_table(
        ATLAS_ROOT / "normalized" / "documents" / "documents.parquet",
        columns=["document_id", "source_id", "text", "text_sha256", "norm_text_sha256"],
    )
    atlas_exact_hashes = set()
    atlas_norm_hashes = set()
    atlas_sent_hashes = set()
    atlas_6grams = set()

    for r in docs_tbl.to_pylist():
        atlas_exact_hashes.add(r["text_sha256"])
        atlas_norm_hashes.add(r["norm_text_sha256"])
        txt = r["text"]
        for s in re.split(r"(?<=[.!?])\s+|\n+", txt):
            ns = norm_ws(s)
            if len(ns.split()) >= 5:
                atlas_sent_hashes.add(sha256_bytes(ns.encode("utf-8")))
        atlas_6grams.update(extract_6grams(txt))

    gum_wiki_titles = set()
    for line in (LA02_RAW / "gum_coref/coref/wiki_map.tab").read_text(encoding="utf-8").splitlines():
        if line and not line.startswith("#"):
            parts = line.split("\t")
            if parts:
                gum_wiki_titles.add(norm_ws(parts[0].replace("_", " ")))

    stats_acc = Counter()
    all_docs = []
    all_obs_by_doc = {}
    all_rels_by_doc = {}
    all_geom_by_doc = {}

    # 2. Load LA-02 DA-REG historical regression (GUM + LitBank) -> LA2-H
    reg_docs = pq.read_table(LA02_ROOT / "regression/da_reg_documents.parquet").to_pylist()
    for d in reg_docs:
        did = d["document_id"]
        d_new = {
            "document_id": did,
            "root_id": d["root_id"],
            "component_root_id": f"reg:{d['root_id']}",
            "work_group_id": d["root_id"],
            "source_id": d["source_id"],
            "source_document_id": d["source_document_id"],
            "source_revision": d["source_revision"],
            "native_split": d.get("la01r_partition", "regression"),
            "partition": d["la02_partition"],
            "exposure_status": "EXPOSED_REGRESSION_ONLY",
            "license": d["license"],
            "authority_tier": d["authority_tier"],
            "coordinate_origin": d["coordinate_origin"],
            "paragraph_geometry": d["paragraph_geometry"],
            "coverage_status": "COMPLETE_WITHIN_DECLARED_SCOPE",
            "source_context_recovery_policy": "ORIGINAL_FULL_DOCUMENT_BYTES",
            "byte_length": d["byte_length"],
            "text_sha256": d["text_sha256"],
            "norm_text_sha256": sha256_bytes(norm_ws(d["text"]).encode("utf-8")),
            "paragraph_count": d["paragraph_count"],
            "sentence_count": d["sentence_count"],
            "token_count": d["token_count"],
            "text": d["text"],
        }
        all_docs.append(d_new)
        all_obs_by_doc[did] = []
        all_rels_by_doc[did] = []

    for o in pq.read_table(LA02_ROOT / "regression/da_reg_occurrences.parquet").to_pylist():
        did = o["document_id"]
        if did not in all_obs_by_doc:
            continue
        all_obs_by_doc[did].append({
            "observation_id": o["occurrence_id"],
            "document_id": did,
            "source_id": o["source_id"],
            "annotation_layer": "entity" if o["entity_supervision_available"] else "coreference",
            "start_byte": o["start_byte"],
            "end_byte": o["end_byte"],
            "surface_text": o["surface_text"],
            "native_label": o["native_label"],
            "mention_kind": o["mention_kind"],
            "dv_disposition": o["dv_disposition"],
            "mapped_label": o["mapped_label"],
            "entity_supervision_available": o["entity_supervision_available"],
            "type_supervision_available": o["type_supervision_available"],
            "identity_supervision_available": o["identity_supervision_available"],
            "ontology_supported": o["ontology_supported"],
            "annotation_authority": o["annotation_authority"],
            "coverage_status": o["coverage_status"],
            "identity_cluster_id": o["identity_cluster_id"],
            "nesting_depth": o["nesting_depth"],
        })

    for r in pq.read_table(LA02_ROOT / "regression/da_reg_relationships.parquet").to_pylist():
        did = r["document_id"]
        if did not in all_rels_by_doc:
            continue
        all_rels_by_doc[did].append({
            "relationship_id": r["relationship_id"],
            "document_root": r["document_root"],
            "document_id": did,
            "document_revision": r["document_revision"],
            "source_occurrence_id": r["source_occurrence_id"],
            "target_occurrence_id": r["target_occurrence_id"],
            "native_relationship_type": r["native_relationship_type"],
            "normalized_relationship_type": r["normalized_relationship_type"],
            "observability_regime": "STANDARD_LOCAL",
            "annotation_authority": r["annotation_authority"],
            "derivation_method": r["derivation_method"],
            "source_interval": r["source_interval"],
            "target_interval": r["target_interval"],
            "sentence_distance": r["sentence_distance"],
            "paragraph_distance": r["paragraph_distance"],
            "token_distance": r["token_distance"],
            "permitted_lanes": ["LA2-H"],
            "provenance_reference": r["provenance_reference"],
        })

    for l in (LA02_ROOT / "geometry/da_reg_geometry.jsonl").read_text(encoding="utf-8").splitlines():
        if l.strip():
            g = json.loads(l)
            all_geom_by_doc[g["document_id"]] = g

    # 3. Screen & normalize fresh candidate pools
    fresh_docs = []
    firewall_report = defaultdict(Counter)

    def screen_fresh(doc_rec: dict, occs: list, rels: list, geom: dict, fam: str, strict_6gram: bool = True) -> bool:
        if doc_rec["text_sha256"] in atlas_exact_hashes or doc_rec["norm_text_sha256"] in atlas_norm_hashes:
            firewall_report[fam]["excluded_atlas_hash"] += 1
            return False
        sent_hit = any(
            sha256_bytes(norm_ws(s).encode("utf-8")) in atlas_sent_hashes
            for s in re.split(r"(?<=[.!?])\s+|\n+", doc_rec["text"])
            if len(norm_ws(s).split()) >= 6
        )
        if sent_hit:
            firewall_report[fam]["excluded_atlas_sentence"] += 1
            return False
        g_hits = len(extract_6grams(doc_rec["text"]) & atlas_6grams)
        if strict_6gram and g_hits > 0:
            firewall_report[fam]["excluded_atlas_6gram_overlap"] += 1
            return False
        if not strict_6gram and g_hits > 0:
            if g_hits >= 12:
                firewall_report[fam]["excluded_atlas_heavy_6gram_overlap"] += 1
                return False
            firewall_report[fam]["incidental_boilerplate_6gram_docs"] += 1
        firewall_report[fam]["admitted_clean"] += 1
        fresh_docs.append(doc_rec)
        all_obs_by_doc[doc_rec["document_id"]] = occs
        all_rels_by_doc[doc_rec["document_id"]] = rels
        all_geom_by_doc[doc_rec["document_id"]] = geom
        return True

    # 3a. CRAFT v5 train+dev
    train_ids = [x.strip() for x in (LA02_RAW / "craft_v5/articles/ids/craft-ids-train.txt").read_text(encoding="utf-8").splitlines() if x.strip()]
    dev_ids = [x.strip() for x in (LA02_RAW / "craft_v5/articles/ids/craft-ids-dev.txt").read_text(encoding="utf-8").splitlines() if x.strip()]
    test_ids = {x.strip() for x in (LA02_RAW / "craft_v5/articles/ids/craft-ids-test.txt").read_text(encoding="utf-8").splitlines() if x.strip()}
    for pid in sorted(set(train_ids + dev_ids) - test_ids):
        sp = "train" if pid in train_ids else "dev"
        doc_rec, occs, rels, geom = parse_craft_article(pid, sp, stats_acc)
        screen_fresh(doc_rec, occs, rels, geom, "craft_v5", strict_6gram=False)

    # 3b. Re-DocRED + Re2-DocRED layered alignment
    rel_info = json.loads(gzip.decompress((LA02_RAW / "re_docred/rel_info.json.gz").read_bytes()).decode("utf-8"))
    re2_by_split_title = {}
    for re2_sp, rd_sp in [("train", "train_revised"), ("dev", "dev_revised")]:
        re2_data = json.loads((RAW_ROOT / f"re2_docred/dataset/re2docred_{re2_sp}_re.json").read_text(encoding="utf-8"))
        for item in re2_data:
            re2_by_split_title[(rd_sp, item["title"])] = item

    seen_rd_titles = set()
    seen_rd_norms = set()
    for sp in ["train_revised", "dev_revised"]:
        rd_data = json.loads((LA02_RAW / f"re_docred/{sp}.json").read_text(encoding="utf-8"))
        for idx_num, d in enumerate(rd_data):
            tnorm = norm_ws(d["title"])
            ftext = " ".join(" ".join(s) for s in d["sents"])
            nth = sha256_bytes(norm_ws(ftext).encode("utf-8"))
            eth = sha256_bytes(ftext.encode("utf-8"))
            if tnorm in gum_wiki_titles:
                firewall_report["re_docred"]["excluded_gum_wiki_title"] += 1
                continue
            if eth in atlas_exact_hashes or nth in atlas_norm_hashes:
                firewall_report["re_docred"]["excluded_atlas_hash"] += 1
                continue
            if tnorm in seen_rd_titles or nth in seen_rd_norms:
                firewall_report["re_docred"]["excluded_internal_dup"] += 1
                continue
            if any(sha256_bytes(norm_ws(" ".join(s)).encode("utf-8")) in atlas_sent_hashes for s in d["sents"] if len(s) >= 5):
                firewall_report["re_docred"]["excluded_atlas_sentence"] += 1
                continue
            multi_clusters = sum(1 for cl in d.get("vertexSet", []) if len(cl) >= 2)
            if len(d["sents"]) < 6 or sum(len(s) for s in d["sents"]) < 120 or multi_clusters < 2:
                firewall_report["re_docred"]["filtered_short_or_sparse"] += 1
                continue
            d_re2 = re2_by_split_title.get((sp, d["title"]))
            doc_rec, occs, rels, geom = parse_redocred_and_re2(idx_num, d, d_re2, sp, rel_info, stats_acc)
            if screen_fresh(doc_rec, occs, rels, geom, "re_docred"):
                seen_rd_titles.add(tnorm)
                seen_rd_norms.add(nth)

    # 3c. FantasyCoref GFT_split1 (train + dev ONLY)
    for sp in ["train", "dev"]:
        fc_path = RAW_ROOT / f"fantasycoref/data/GFT_split1/{sp}.english.v4_gold_conll"
        for doc_rec, occs, rels, geom in parse_fantasycoref_file(fc_path, sp, stats_acc):
            screen_fresh(doc_rec, occs, rels, geom, "fantasycoref", strict_6gram=False)

    # 3d. SciER PLM (train + dev ONLY)
    for sp in ["train", "dev"]:
        for idx_num, line in enumerate((RAW_ROOT / f"scier/SciER/PLM/{sp}.jsonl").read_text(encoding="utf-8").splitlines()):
            if not line.strip():
                continue
            doc_rec, occs, rels, geom = parse_scier_doc(json.loads(line), sp, idx_num, stats_acc)
            screen_fresh(doc_rec, occs, rels, geom, "scier", strict_6gram=False)

    # 3e. UNER_English-EWT (train + dev ONLY)
    for sp in ["train", "dev"]:
        for doc_rec, occs, rels, geom in parse_uner_ewt_file(RAW_ROOT / f"uner_english_ewt/en_ewt-ud-{sp}.iob2", sp, stats_acc):
            if len(occs) == 0 and doc_rec["sentence_count"] < 2:
                firewall_report["uner_en_ewt"]["filtered_empty_single_sentence"] += 1
                continue
            screen_fresh(doc_rec, occs, rels, geom, "uner_en_ewt")

    # 3f. FRAME manual drop check + synthetic UTF-16 test
    frame_selftest = run_synthetic_utf16_selftest()
    frame_docs, frame_drop_info = ingest_frame_drop_dir(BANK_D_ROOT / "sources" / "manual_drop" / "frame_curated_21981061")
    for fd in frame_docs:
        stats_acc["frame_manual_drop_docs"] += 1

    # 4. Internal Connected-Component Root Closure across ALL fresh_docs
    print(f"Computing connected-component closure across {len(fresh_docs)} clean fresh documents...")
    gram_to_docs = defaultdict(list)
    root_to_docs = defaultdict(list)
    for doc in fresh_docs:
        did = doc["document_id"]
        root_to_docs[doc["root_id"]].append(did)
        for g in extract_6grams(doc["text"]):
            gram_to_docs[g].append(did)

    adj_comp = defaultdict(set)
    for dl in root_to_docs.values():
        for i in range(1, len(dl)):
            adj_comp[dl[0]].add(dl[i])
            adj_comp[dl[i]].add(dl[0])

    doc_src_map = {d["document_id"]: d["source_id"] for d in fresh_docs}
    long_doc_srcs = {"atlas:source:craft:v5.0.2", "atlas:source:scier:acl2024", "atlas:source:fantasycoref:v1"}
    pair_shared = Counter()
    for dl in gram_to_docs.values():
        if 1 < len(dl) <= 10:
            for i in range(len(dl)):
                for j in range(i + 1, len(dl)):
                    a, b = (dl[i], dl[j]) if dl[i] < dl[j] else (dl[j], dl[i])
                    pair_shared[(a, b)] += 1
    for (a, b), cnt in pair_shared.items():
        thresh = 15 if (doc_src_map[a] in long_doc_srcs and doc_src_map[b] in long_doc_srcs) else 2
        if cnt >= thresh:
            adj_comp[a].add(b)
            adj_comp[b].add(a)

    comp_id_by_doc = {}
    comp_members = defaultdict(list)
    visited = set()
    c_num = 0
    for doc in fresh_docs:
        did = doc["document_id"]
        if did in visited:
            continue
        c_num += 1
        cid = f"dv2:comp:{c_num:04d}"
        stack = [did]
        visited.add(did)
        while stack:
            cur = stack.pop()
            comp_id_by_doc[cur] = cid
            comp_members[cid].append(cur)
            for nb in adj_comp[cur]:
                if nb not in visited:
                    visited.add(nb)
                    stack.append(nb)

    # Assign partitions strictly by component_root_id!
    # Rule: If ANY member in a component is from a native train split, component CANNOT enter DA-FRESH.
    doc_by_id = {d["document_id"]: d for d in fresh_docs}
    comp_part = {}
    for cid, dids in sorted(comp_members.items()):
        splits = {doc_by_id[did]["native_split"] for did in dids}
        srcs = {doc_by_id[did]["source_id"] for did in dids}
        has_train = any(s in ("train", "train_revised") for s in splits)
        has_dev = any(s in ("dev", "dev_revised") for s in splits)
        if srcs == {"atlas:source:craft:v5.0.2"}:
            r = det_bucket(cid)
            comp_part[cid] = "DA-ACQ" if r < 0.45 else ("DA-CAL" if r < 0.60 else ("DA-SELECT" if r < 0.75 else "DA-FRESH"))
        elif has_dev and not has_train:
            comp_part[cid] = "DA-FRESH"
        else:
            r = det_bucket(cid)
            comp_part[cid] = "DA-ACQ" if r < 0.60 else ("DA-CAL" if r < 0.80 else "DA-SELECT")

    for doc in fresh_docs:
        did = doc["document_id"]
        part = comp_part[comp_id_by_doc[did]]
        doc["component_root_id"] = comp_id_by_doc[did]
        doc["partition"] = part
        doc["exposure_status"] = "UNEXPOSED_FRESH_EVAL_ONLY" if part == "DA-FRESH" else "UNEXPOSED_DEV_FRESH_POOL"
        all_docs.append(doc)

    # Verify zero cross-partition overlap across DA-ACQ, DA-CAL, DA-SELECT, DA-FRESH, DA-REG
    part_names = ["DA-ACQ", "DA-CAL", "DA-SELECT", "DA-FRESH", "DA-REG"]
    by_part_docs = defaultdict(list)
    for d in all_docs:
        if d["partition"] in part_names:
            by_part_docs[d["partition"]].append(d)

    overlaps = {}
    for i in range(len(part_names)):
        for j in range(i + 1, len(part_names)):
            p1, p2 = part_names[i], part_names[j]
            r1 = {d["root_id"] for d in by_part_docs[p1]}
            r2 = {d["root_id"] for d in by_part_docs[p2]}
            c1 = {d["component_root_id"] for d in by_part_docs[p1]}
            c2 = {d["component_root_id"] for d in by_part_docs[p2]}
            overlaps[f"{p1}__vs__{p2}"] = {"root_overlap": len(r1 & r2), "component_overlap": len(c1 & c2)}
            assert len(r1 & r2) == 0 and len(c1 & c2) == 0, f"Overlap between {p1} and {p2}!"

    # Write unified canonical tables on Drive D
    all_docs.sort(key=lambda d: d["document_id"])
    all_obs = []
    all_rels = []
    all_geoms = []
    for d in all_docs:
        did = d["document_id"]
        all_obs.extend(all_obs_by_doc[did])
        all_rels.extend(all_rels_by_doc[did])
        if did in all_geom_by_doc:
            all_geoms.append(all_geom_by_doc[did])

    for old_jsonl in NORM_ROOT.glob("*.jsonl"):
        old_jsonl.unlink()

    def write_parquet_union(rows: list[dict], out_path: Path) -> None:
        all_keys = list(rows[0].keys())
        seen = set(all_keys)
        for r in rows:
            for k in r:
                if k not in seen:
                    seen.add(k)
                    all_keys.append(k)
        norm_rows = [{k: r.get(k, None) for k in all_keys} for r in rows]
        pq.write_table(pa.Table.from_pylist(norm_rows), out_path, compression="zstd")

    write_parquet_union(all_docs, NORM_ROOT / "documents.parquet")
    write_parquet_union(all_obs, NORM_ROOT / "observations.parquet")
    write_parquet_union(all_rels, NORM_ROOT / "relationships.parquet")
    write_parquet_union(all_geoms, NORM_ROOT / "geometry.parquet")

    # Write partition index manifests (lightweight IDs, no duplicate text!)
    for p in part_names + ["DA-REG-EXCLUDED"]:
        sub_docs = [d for d in all_docs if d["partition"] == p]
        slug = p.lower().replace("-", "_")
        (PART_ROOT / f"{slug}_doc_refs.json").write_text(
            json.dumps({
                "partition": p,
                "document_count": len(sub_docs),
                "document_ids": [d["document_id"] for d in sub_docs],
            }, indent=2) + "\n",
            encoding="utf-8",
        )

    part_summary = {}
    for p in part_names:
        sub_d = by_part_docs[p]
        sub_dids = {d["document_id"] for d in sub_d}
        sub_o = [o for o in all_obs if o["document_id"] in sub_dids]
        sub_r = [r for r in all_rels if r["document_id"] in sub_dids]
        part_summary[p] = {
            "documents": len(sub_d),
            "roots": len({d["root_id"] for d in sub_d}),
            "components": len({d["component_root_id"] for d in sub_d}),
            "observations": len(sub_o),
            "relationships": len(sub_r),
            "by_source": dict(Counter(d["source_id"] for d in sub_d)),
        }

    receipt = {
        "contract": "dv-bankv2.firewall-and-normalization/v1",
        "generated_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "elapsed_sec": round(time.perf_counter() - t0, 3),
        "screened_la00_docs": len(docs_tbl),
        "screened_la00_6grams": len(atlas_6grams),
        "firewall_screening": {k: dict(v) for k, v in firewall_report.items()},
        "frame_xmi_ingestor": {
            "selftest": frame_selftest,
            "manual_drop": frame_drop_info,
        },
        "stats_counters": {k: int(v) for k, v in stats_acc.items()},
        "cross_partition_overlaps": overlaps,
        "totals": {
            "documents": len(all_docs),
            "observations": len(all_obs),
            "relationships": len(all_rels),
            "geometries": len(all_geoms),
        },
        "partition_summary": part_summary,
    }
    (BANK_D_ROOT / "receipts" / "NORMALIZATION-AND-FIREWALL-SUMMARY.json").write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    (WS_ROOT / "receipts" / "NORMALIZATION-AND-FIREWALL-SUMMARY.json").write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(f"Stage 02 DONE in {time.perf_counter() - t0:.2f}s | docs={len(all_docs)}, obs={len(all_obs)}, rels={len(all_rels)}")
    print(json.dumps(part_summary, indent=2))


if __name__ == "__main__":
    main()
