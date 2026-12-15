"""Compare committed text-only R13 judgments to v6 targets on the blind panel."""

from __future__ import annotations

import json
import re
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
PRIVATE = ROOT / "validation" / "blind-private"
INPUT_PATH = PRIVATE / "R13_BLIND_INPUT_ONLY.jsonl"
COMMIT_PATH = PRIVATE / "R13_BLIND_TEXT_REVIEW_COMMIT.json"
KEY_PATH = PRIVATE / "R13_BLIND_SELECTION_KEY.json"
PERSON_TYPES = {"person"}


def read_jsonl(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def load_targets() -> dict[str, dict]:
    return {a["document_id"]: a for split in ("train", "dev")
            for a in read_jsonl(ROOT / "data" / split / "gold_annotations.jsonl")}


def record_map(ann: dict) -> dict[str, list[dict]]:
    out = {}
    for rec in ann["semantic_records"]:
        out.setdefault(rec["predicate"], []).append(rec)
    return out


def role(rec: dict, name: str) -> dict:
    return next(p for p in rec["participants"] if p["role"] == name)


def people(ann: dict) -> list[str]:
    first = {}
    for m in ann["mentions"]:
        if m["entity_type"] in PERSON_TYPES and m["entity_cluster_id"] is not None:
            first[m["entity_cluster_id"]] = min(first.get(m["entity_cluster_id"], m["span"]["start_byte"]), m["span"]["start_byte"])
    return [cid for cid, _ in sorted(first.items(), key=lambda pair: pair[1])]


def cluster_for_occurrence(ann: dict, text: str, phrase: str, occurrence: int = 0) -> str | None:
    positions = [m.start() for m in re.finditer(re.escape(phrase), text)]
    if occurrence >= len(positions):
        return None
    start = len(text[:positions[occurrence]].encode("utf-8"))
    end = start + len(phrase.encode("utf-8"))
    candidates = {m["entity_cluster_id"] for m in ann["mentions"]
                  if m["entity_cluster_id"] is not None
                  and m["span"]["start_byte"] <= start and m["span"]["end_byte"] >= end}
    if len(candidates) == 1:
        return next(iter(candidates))
    exact = {m["entity_cluster_id"] for m in ann["mentions"]
             if m["entity_cluster_id"] is not None and m["span"]["start_byte"] == start
             and m["span"]["end_byte"] == end}
    return next(iter(exact)) if len(exact) == 1 else None


def people_in_span(ann: dict, span: str, full_text: str) -> list[str]:
    start_char = full_text.find(span)
    if start_char < 0:
        return []
    start = len(full_text[:start_char].encode("utf-8"))
    end = start + len(span.encode("utf-8"))
    first = {}
    for m in ann["mentions"]:
        pos = m["span"]["start_byte"]
        if m["entity_type"] == "person" and m["entity_cluster_id"] is not None and start <= pos < end:
            first[m["entity_cluster_id"]] = min(first.get(m["entity_cluster_id"], pos), pos)
    return [cid for cid, _ in sorted(first.items(), key=lambda pair: pair[1])]


def check_doc(row: dict, ann: dict) -> list[str]:
    text, fam = row["text"], row["family_id"]
    by = record_map(ann)
    errors: list[str] = []
    if fam == "B1":
        expected = "beside" if re.search(r"\b(?:beside)\b", text) else "inside"
        if expected == "beside":
            if len(by.get("beside", [])) != 1 or by["beside"][0]["directionality"] != "symmetric":
                errors.append("B1_beside_direction")
            if len(by.get("inside", [])) != 1:
                errors.append("B1_outer_inside_count")
        else:
            if len(by.get("inside", [])) != 2:
                errors.append("B1_inside_count")
        for rec in by.get("inside", []):
            if role(rec, "theme")["resolution_status"] != "resolved" or role(rec, "location")["resolution_status"] != "resolved":
                errors.append("B1_inside_roles_unresolved")
    elif fam == "B2":
        if len(by.get("meet", [])) != 1 or len(by.get("carry", [])) != 1:
            errors.append("B2_record_inventory")
        else:
            m = by["meet"][0]
            if {p["entity_cluster_id"] for p in m["participants"]} != set(people(ann)):
                errors.append("B2_meet_people")
            alias_clusters = {m["entity_cluster_id"] for m in ann["mentions"] if m["mention_kind"] == "alias"}
            if not alias_clusters or not alias_clusters.issubset(set(people(ann))):
                errors.append("B2_alias_identity")
            pron = re.search(r"\b(She|He) carried\b", text, re.I)
            pron_mentions = [m for m in ann["mentions"] if pron and m["span"]["text"] == pron.group(1)]
            if not pron or not pron_mentions or role(by["carry"][0], "agent")["entity_cluster_id"] != pron_mentions[-1]["entity_cluster_id"]:
                errors.append("B2_pronoun_carry_binding")
    elif fam == "B3":
        if len(by.get("meet", [])) != 1 or len(by.get("sign", [])) != 1:
            errors.append("B3_record_inventory")
        else:
            pilot = [m for m in ann["mentions"] if re.search(r"\bpilot\b", m["span"]["text"], re.I)]
            curator = [m for m in ann["mentions"] if re.search(r"\bcurator\b", m["span"]["text"], re.I)]
            if not pilot or not curator or pilot[0]["entity_cluster_id"] == curator[0]["entity_cluster_id"]:
                errors.append("B3_namesake_identity")
            signer = role(by["sign"][0], "agent")
            if "does not identify whether" in text:
                expected = {pilot[0]["entity_cluster_id"], curator[0]["entity_cluster_id"]} if pilot and curator else set()
                if signer["resolution_status"] != "unresolved" or set(signer["candidate_cluster_ids"]) != expected:
                    errors.append("B3_unresolved_signer")
            elif signer["resolution_status"] != "resolved" or signer["entity_cluster_id"] != (pilot[0]["entity_cluster_id"] if pilot else None):
                errors.append("B3_pilot_signer")
    elif fam == "B4":
        if len(by.get("protect", [])) != 1:
            errors.append("B4_record_inventory")
        else:
            rec = by["protect"][0]
            ps = people(ann)
            passive = bool(re.search(r"\bwas (?:shielded|defended) by\b", text))
            expected_agent = ps[-1] if passive and ps else ps[0] if ps else None
            expected_patient = ps[0] if passive and ps else ps[-1] if ps else None
            if role(rec, "agent")["entity_cluster_id"] != expected_agent or role(rec, "patient")["entity_cluster_id"] != expected_patient:
                errors.append("B4_direction_role_binding")
    elif fam == "B5":
        for predicate, direction in (("colleague_of", "symmetric"), ("communicate", "reciprocal")):
            if len(by.get(predicate, [])) != 1 or by[predicate][0]["directionality"] != direction:
                errors.append(f"B5_{predicate}_semantics")
        if len(by.get("handover", [])) != 1:
            errors.append("B5_handover_inventory")
        else:
            rec = by["handover"][0]
            phrase = next((s for s in text.split(". ") if re.search(r"\b(handed|passed|received)\b", s)), text)
            phrase_people = people_in_span(ann, phrase, text)
            recipient_subject = "received" in phrase or "was handed" in phrase
            agent = phrase_people[-1] if recipient_subject and phrase_people else phrase_people[0] if phrase_people else None
            recipient = phrase_people[0] if recipient_subject and phrase_people else phrase_people[-1] if phrase_people else None
            if role(rec, "agent")["entity_cluster_id"] != agent or role(rec, "recipient")["entity_cluster_id"] != recipient:
                errors.append("B5_handover_direction")
    elif fam == "B6":
        if len(by.get("send", [])) != 1:
            errors.append("B6_send_inventory")
        else:
            rec = by["send"][0]
            predicate_clause = next((s for s in text.split(". ") if re.search(r"\b(send|sent|dispatch|dispatched)\b", s)), text)
            clause_people = people_in_span(ann, predicate_clause, text)
            passive = bool(re.search(r"\b(?:sent|dispatched) to .+? by\b", predicate_clause))
            agent = clause_people[-1] if passive and clause_people else clause_people[0] if clause_people else None
            recipient = clause_people[0] if passive and clause_people else clause_people[-1] if clause_people else None
            if role(rec, "agent")["entity_cluster_id"] != agent or role(rec, "recipient")["entity_cluster_id"] != recipient:
                errors.append("B6_send_direction")
            expected_pol = "unknown" if "does not establish whether" in text else "negated" if re.search(r"\bnot (?:send|sent|dispatch|dispatched)\b", text) or re.search(r"\bwill not\b|\bwould not\b", text) else "affirmed"
            expected_mod = "uncertain" if "does not establish whether" in text else "hypothetical" if "If conditions permit" in text else "possible" if re.search(r"\b(may|might|possible)\b", text) else "asserted"
            if rec["polarity"] != expected_pol or rec["modality"] != expected_mod:
                errors.append("B6_polarity_modality")
    elif fam == "B7":
        rs = by.get("operational", [])
        if len(rs) != 2:
            errors.append("B7_operational_inventory")
        else:
            old = next((r for r in rs if r["temporal_state"] == "superseded"), None)
            current = next((r for r in rs if r["temporal_state"] == "current"), None)
            if not old or not current or old["polarity"] == current["polarity"]:
                errors.append("B7_replacement_status")
            else:
                old_cid = old["attribution"]["attribution_entity_cluster_id"]
                old_mentions = [m for m in ann["mentions"] if m["entity_cluster_id"] == old_cid]
                old_source_is_person = "described" in text
                old_ok = any(m["entity_type"] == "person" for m in old_mentions) if old_source_is_person else any("bulletin" in m["span"]["text"].lower() for m in old_mentions)
                if not old_cid or not old_ok:
                    errors.append("B7_old_source_attribution")
                current_cid = current["attribution"]["attribution_entity_cluster_id"]
                current_mentions = [m for m in ann["mentions"] if m["entity_cluster_id"] == current_cid]
                if "corrected it" in text or "issued a correction" in text:
                    if not current_cid or not any(m["entity_type"] == "person" for m in current_mentions):
                        errors.append("B7_correction_reporter_attribution")
                elif "bulletin from" in text:
                    if not current_cid or not any("bulletin" in m["span"]["text"].lower() for m in current_mentions):
                        errors.append("B7_current_bulletin_attribution")
    elif fam == "B8":
        if len(by.get("place_in", [])) != 1 or len(by.get("inside", [])) != 1:
            errors.append("B8_record_inventory")
        else:
            place = by["place_in"][0]
            inside = by["inside"][0]
            expected_pol = "negated" if "did not place" in text else "affirmed"
            if place["polarity"] != expected_pol or place["attribution"]["source_kind"] not in {"quoted", "reported"}:
                errors.append("B8_place_in_scope")
            if inside["modality"] != "possible" or inside["polarity"] != "affirmed" or inside["attribution"]["source_kind"] != "reported":
                errors.append("B8_possible_inside_scope")
            cid = role(place, "location")["entity_cluster_id"]
            type_map = {c["entity_cluster_id"]: c["entity_type"] for c in ann["entity_clusters"]}
            if not cid or type_map.get(cid) != "object":
                errors.append("B8_container_type_role")
    return errors


def main() -> None:
    commit = json.loads(COMMIT_PATH.read_text(encoding="utf-8"))
    key = json.loads(KEY_PATH.read_text(encoding="utf-8"))
    selected_ids = {d for r in key["roots"] for d in r["document_ids"]}
    panel = [r for r in read_jsonl(INPUT_PATH) if r["document_id"] in selected_ids]
    targets = load_targets()
    failures = []
    family_counts = {f"B{i}": {"documents": 0, "errors": 0} for i in range(1, 9)}
    for row in panel:
        errors = check_doc(row, targets[row["document_id"]])
        family_counts[row["family_id"]]["documents"] += 1
        family_counts[row["family_id"]]["errors"] += len(errors)
        for error in errors:
            failures.append({"document_id": row["document_id"], "split": row["split"],
                             "family_id": row["family_id"], "error": error})
    report = {
        "schema": "ff-kestrel-00n.r13-blind-comparison.v1",
        "blind_commit_sha256": __import__("hashlib").sha256(COMMIT_PATH.read_bytes()).hexdigest(),
        "comparison": "postcommit text-derived construction checks against target annotations",
        "reviewer_claim": "single reviewer; bounded developmental audit, not human gold or formal qualification",
        "roots": len(key["roots"]),
        "documents": len(panel),
        "roots_by_split_family": {split: {f: sum(r["split"] == split and r["family_id"] == f for r in key["roots"]) for f in (f"B{i}" for i in range(1, 9))} for split in ("train", "dev")},
        "family_counts": family_counts,
        "discrepancy_count": len(failures),
        "discrepancies": failures,
        "disposition": "pass_bounded_targeted_comparison" if not failures and len(panel) == 256 else "fail_or_incomplete",
        "limitations": ["This audit is one Codex review, not independent multi-annotator or human adjudication.",
                        "Targeted semantic checks cover the declared controlled constructions, not every possible English reading.",
                        "No claims of formal qualification or exhaustive semantic validation."],
    }
    out = ROOT / "receipts" / "BLIND_SEMANTIC_AUDIT_R13_V03.json"
    if out.exists():
        raise SystemExit(f"refusing to replace previous audit attempt: {out}")
    out.write_text(json.dumps(report, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({k: report[k] for k in ("roots", "documents", "family_counts", "discrepancy_count", "disposition")}, sort_keys=True))
    if failures:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
