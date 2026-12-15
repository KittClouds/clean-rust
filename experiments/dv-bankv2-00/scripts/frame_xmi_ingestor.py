"""FRAME (Zenodo 21981061) UIMA XMI / CAS Ingestor & UTF-16 -> UTF-8 Converter.

Implements the exact extraction contract from stefanieschneider/frame-toolset:
- Layers: webanno.custom.Namedentity (metadata), webanno.custom.Content (content),
  webanno.custom.Coreference (coreference) and their relation counterparts.
- Converts UIMA/Java UTF-16 code-unit offsets (including surrogate pairs) to exact
  half-open UTF-8 byte offsets.
- Separates art-historical nominal concepts from DV named-entity types.
"""

import hashlib
import io
import json
import zipfile
import xml.etree.ElementTree as ET
from pathlib import Path

FRAME_TO_DV_ONTOLOGY = {
    "Person": ("Person", "ENTITY_TYPED", True, True, True),
    "Artist": ("Person", "ENTITY_TYPED", True, True, True),
    "Creator": ("Person", "ENTITY_TYPED", True, True, True),
    "Organization": ("Organization", "ENTITY_TYPED", True, True, True),
    "Institution": ("Organization", "ENTITY_TYPED", True, True, True),
    "Collection": ("Organization", "ENTITY_TYPED", True, True, True),
    "Place": ("Place", "ENTITY_TYPED", True, True, True),
    "Location": ("Place", "ENTITY_TYPED", True, True, True),
    "Artwork": ("NamedArtifact", "ENTITY_TYPED", True, True, True),
    "Title": ("NamedArtifact", "ENTITY_TYPED", True, True, True),
}


def build_utf16_to_utf8_table(text: str) -> list[int]:
    """Map every UTF-16 code-unit index [0..len_utf16] to its exact UTF-8 byte offset."""
    u16_to_u8 = [0]
    u8_pos = 0
    for ch in text:
        u16_units = len(ch.encode("utf-16-le")) // 2
        u8_len = len(ch.encode("utf-8"))
        for _ in range(u16_units - 1):
            # Inside a surrogate pair: point to start of scalar value in UTF-8
            u16_to_u8.append(u8_pos)
        u8_pos += u8_len
        u16_to_u8.append(u8_pos)
    return u16_to_u8


def parse_xmi_bytes(xmi_bytes: bytes, doc_id: str, root_id: str, provenance_ref: str) -> dict:
    """Parse a UIMA CAS XMI document in pure Python stdlib with exact UTF-16->UTF-8 conversion."""
    root = ET.fromstring(xmi_bytes)
    XMI_ID = "{http://www.omg.org/XMI}id"

    sofa_text = None
    for el in root.iter():
        if el.tag.endswith("Sofa") and "sofaString" in el.attrib:
            sofa_text = el.attrib["sofaString"]
            break
    if sofa_text is None:
        raise ValueError(f"Missing cas:Sofa sofaString in {doc_id}")

    tb = sofa_text.encode("utf-8")
    u16_to_u8 = build_utf16_to_utf8_table(sofa_text)

    def convert_span(begin_u16: int, end_u16: int) -> tuple[int, int, str]:
        if begin_u16 < 0 or end_u16 > len(u16_to_u8) - 1 or begin_u16 >= end_u16:
            raise ValueError(f"Invalid UTF-16 span [{begin_u16}, {end_u16}) for {doc_id}")
        bs = u16_to_u8[begin_u16]
        be = u16_to_u8[end_u16]
        return bs, be, tb[bs:be].decode("utf-8")

    # Index all annotation elements by xmi:id
    by_xmi_id = {}
    for el in root:
        xid = el.attrib.get(XMI_ID)
        if xid is not None:
            by_xmi_id[xid] = el

    LAYER_SPECS = {
        "Namedentity": ("metadata", "EntityType", "named_entity"),
        "Content": ("content", "ContentType", "semantic_concept"),
        "Coreference": ("coreference", None, "discourse_referent"),
    }
    REL_SPECS = {
        "Namedentityrelations": ("metadata", "ART_METADATA_RELATION"),
        "Contentrelations": ("content", "ART_CONTENT_RELATION"),
        "Coreferencerelation": ("coreference", "IDENTITY"),
    }

    xid_to_occ = {}
    observations = []
    occ_idx = 0

    for el in root:
        local = el.tag.split("}")[-1]
        if local in LAYER_SPECS and "begin" in el.attrib and "end" in el.attrib:
            layer, attr_name, default_kind = LAYER_SPECS[local]
            bs, be, surf = convert_span(int(el.attrib["begin"]), int(el.attrib["end"]))
            raw_label = el.attrib.get(attr_name, "COREF_MENTION") if attr_name else "COREF_MENTION"
            mapped, dv_disp, ent_sup, typ_sup, ont_sup = FRAME_TO_DV_ONTOLOGY.get(
                raw_label,
                (None, "ENTITY_OUT_OF_ONTOLOGY" if layer != "coreference" else "UNANNOTATED", layer != "coreference", False, False),
            )
            occ_idx += 1
            oid = f"dv2:occ:frame:{doc_id}:o{occ_idx}"
            occ = {
                "observation_id": oid,
                "document_id": f"atlas:document:frame:{doc_id}",
                "source_id": "atlas:source:frame:curated:21981061",
                "annotation_layer": layer,
                "start_byte": bs,
                "end_byte": be,
                "surface_text": surf,
                "native_label": raw_label,
                "mention_kind": default_kind if ont_sup else ("common_nominal" if layer != "coreference" else "discourse_referent"),
                "dv_disposition": dv_disp,
                "mapped_label": mapped,
                "entity_supervision_available": ent_sup,
                "type_supervision_available": typ_sup,
                "identity_supervision_available": True,
                "ontology_supported": ont_sup,
                "annotation_authority": "H1",
                "coverage_status": "COMPLETE_WITHIN_DECLARED_SCOPE",
                "identity_cluster_id": None,
                "nesting_depth": 0,
            }
            observations.append(occ)
            if XMI_ID in el.attrib:
                xid_to_occ[el.attrib[XMI_ID]] = occ

    relationships = []
    rel_idx = 0
    for el in root:
        local = el.tag.split("}")[-1]
        if local in REL_SPECS:
            layer, norm_type = REL_SPECS[local]
            gov_id = el.attrib.get("Governor")
            dep_id = el.attrib.get("Dependent")
            if gov_id not in xid_to_occ or dep_id not in xid_to_occ:
                continue
            oa, ob = xid_to_occ[gov_id], xid_to_occ[dep_id]
            rel_idx += 1
            relationships.append({
                "relationship_id": f"dv2:rel:frame:{doc_id}:r{rel_idx}",
                "document_root": root_id,
                "document_id": f"atlas:document:frame:{doc_id}",
                "document_revision": "zenodo:21981061",
                "source_occurrence_id": oa["observation_id"],
                "target_occurrence_id": ob["observation_id"],
                "native_relationship_type": el.attrib.get("Relationship", norm_type),
                "normalized_relationship_type": norm_type,
                "observability_regime": "STANDARD_LOCAL",
                "annotation_authority": "H1",
                "derivation_method": f"frame_uima_xmi_{layer}",
                "source_interval": [oa["start_byte"], oa["end_byte"]],
                "target_interval": [ob["start_byte"], ob["end_byte"]],
                "sentence_distance": 0,
                "paragraph_distance": 0,
                "token_distance": 0,
                "permitted_lanes": ["LA2-T", "LA2-I", "LA2-J", "LA2-R"] if layer == "metadata" else ["LA2-I", "LA2-R"],
                "provenance_reference": provenance_ref,
            })

    return {
        "document_id": f"atlas:document:frame:{doc_id}",
        "root_id": root_id,
        "text": sofa_text,
        "byte_length": len(tb),
        "text_sha256": hashlib.sha256(tb).hexdigest(),
        "observations": observations,
        "relationships": relationships,
    }


def run_synthetic_utf16_selftest() -> dict:
    """Verify UTF-16 surrogate pair -> UTF-8 byte offset conversion on synthetic UIMA XMI."""
    # U+1D11E (MUSICAL SYMBOL G CLEF) takes 2 UTF-16 code units and 4 UTF-8 bytes!
    sample_text = "𝄞 Painting by Rembrandt van Rijn in Amsterdam shows a lute."
    # Check UTF-16 positions:
    # "𝄞" = u16[0:2], " " = u16[2:3], "Painting" = u16[3:11], " by " = u16[11:15],
    # "Rembrandt van Rijn" = u16[15:33], " in " = u16[33:37], "Amsterdam" = u16[37:46],
    # " shows a " = u16[46:55], "lute" = u16[55:59]
    xmi = f"""<?xml version="1.0" encoding="UTF-8"?>
<xmi:XMI xmlns:xmi="http://www.omg.org/XMI" xmlns:cas="http:///uima/cas.ecore" xmlns:custom="http:///webanno/custom.ecore">
  <cas:Sofa xmi:id="1" sofaNum="1" sofaID="_InitialView" sofaString="{sample_text}"/>
  <custom:Namedentity xmi:id="10" sofa="1" begin="15" end="33" EntityType="Artist"/>
  <custom:Namedentity xmi:id="11" sofa="1" begin="37" end="46" EntityType="Place"/>
  <custom:Content xmi:id="12" sofa="1" begin="55" end="59" ContentType="MusicalInstrument"/>
  <custom:Namedentityrelations xmi:id="20" Governor="10" Dependent="11" Relationship="created_in"/>
</xmi:XMI>""".encode("utf-8")

    parsed = parse_xmi_bytes(xmi, "synth_frame_001", "root:frame:synth:001", "synthetic_selftest.xmi")
    obs = {o["native_label"]: o for o in parsed["observations"]}
    tb = parsed["text"].encode("utf-8")
    assert obs["Artist"]["surface_text"] == "Rembrandt van Rijn"
    assert tb[obs["Artist"]["start_byte"]:obs["Artist"]["end_byte"]].decode("utf-8") == "Rembrandt van Rijn"
    assert obs["Artist"]["start_byte"] == 17  # 4 (clef) + 13 ASCII bytes!
    assert obs["Artist"]["mapped_label"] == "Person"
    assert obs["Place"]["surface_text"] == "Amsterdam"
    assert obs["Place"]["mapped_label"] == "Place"
    assert obs["MusicalInstrument"]["surface_text"] == "lute"
    assert obs["MusicalInstrument"]["dv_disposition"] == "ENTITY_OUT_OF_ONTOLOGY"
    assert obs["MusicalInstrument"]["mapped_label"] is None
    assert len(parsed["relationships"]) == 1
    assert parsed["relationships"][0]["normalized_relationship_type"] == "ART_METADATA_RELATION"

    # Verify zip bundle loading
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as zf:
        zf.writestr("CURATION_USER.xmi", xmi)
    buf.seek(0)
    with zipfile.ZipFile(buf, "r") as zf:
        parsed2 = parse_xmi_bytes(zf.read("CURATION_USER.xmi"), "synth_frame_001", "root:frame:synth:001", "zip:CURATION_USER.xmi")
    assert parsed2["text_sha256"] == parsed["text_sha256"]

    return {
        "contract": "dv-bankv2.frame-xmi-ingestor/v1",
        "utf16_surrogate_selftest": "PASS",
        "tested_non_bmp_prefix": "U+1D11E (4 UTF-8 bytes, 2 UTF-16 code units)",
        "verified_artist_utf8_span": [obs["Artist"]["start_byte"], obs["Artist"]["end_byte"]],
        "verified_nominal_ooo_separation": True,
    }


def ingest_frame_drop_dir(drop_dir: Path) -> tuple[list[dict], dict]:
    """Ingest curated FRAME UIMA zip exports if manually dropped on Drive D."""
    zips = sorted(drop_dir.rglob("*.zip"))
    if not zips:
        return [], {"status": "PENDING_MANUAL_DROP", "zips_found": 0}
    docs = []
    for zp in zips:
        with zipfile.ZipFile(zp, "r") as zf:
            xmi_names = [n for n in zf.namelist() if n.endswith(".xmi")]
            for xn in xmi_names:
                did = f"{zp.stem}_{Path(xn).stem}"
                docs.append(parse_xmi_bytes(zf.read(xn), did, f"root:frame:{zp.stem}", f"{zp.name}::{xn}"))
    return docs, {"status": "INGESTED_FROM_MANUAL_DROP", "zips_found": len(zips), "docs_ingested": len(docs)}


if __name__ == "__main__":
    res = run_synthetic_utf16_selftest()
    print(json.dumps(res, indent=2))
