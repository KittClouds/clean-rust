"""Independent row joins and destination accounting over an opened R4 replay."""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
from pathlib import Path
import re

from replay import RUN, INDEX, sha

CORPUS = RUN / "stage0a2r_corpus/dev_b_confirm.jsonl"
PARENT_SCOPE = {"CORE_CF", "STREAM_CONFIRM_SLICE", "REPEATED_ID", "NO_OBS"}


def rows_by_id():
    with CORPUS.open(encoding="utf8") as file:
        rows = [json.loads(line) for line in file]
    assert len(rows) == len({row["prompt_id"] for row in rows})
    return {row["prompt_id"]:row for row in rows}


def token_offsets(row, words):
    """Map public word spans back into the exact pinned prompt bytes."""
    text = row["observation_text"]
    start, end = row["obs_char_span"]
    assert row["prompt_text"][start:end] == text
    cursor = 0
    offsets = []
    for word in words:
        at = text.find(word, cursor)
        if at < 0:
            raise ValueError(f"word absent in pinned observation: {row['prompt_id']}")
        offsets.append((start+at,start+at+len(word)))
        cursor = at+len(word)
    return offsets


def byte_span(row, offsets, pair):
    a,b = pair
    if not 0 <= a <= b < len(offsets):
        raise ValueError("invalid word span")
    text = row["prompt_text"]
    lo = len(text[:offsets[a][0]].encode("utf8"))
    hi = len(text[:offsets[b][1]].encode("utf8"))
    data = text.encode("utf8")
    assert 0 <= lo < hi <= len(data)
    return [lo,hi]


def span_receipt(row, offsets, pair):
    lo,hi=byte_span(row,offsets,pair)
    data=row["prompt_text"].encode("utf8")
    return {"byte_start":lo,"byte_end":hi,
            "span_sha256":hashlib.sha256(data[lo:hi]).hexdigest()}


def classify(row, rec):
    if not row["observed_presence"]:
        return "no_observation"
    if row["slice_kind"] == "ROLE_DELETION_CTRL":
        return "role_deletion_control_not_exact_role_scored"
    gold = {tuple(row["gold_obs_ctx_span"]),tuple(row["gold_obs_ent_span"])}
    got = {tuple(x) for x in rec["unordered_observation_spans"]}
    if gold != got:
        if gold & got:
            return "one_operand_correct_other_outranked"
        if any(a <= d and b >= c for a,b in got for c,d in gold):
            return "overlapping_boundary_or_distractor"
        return "both_operands_outranked"
    if not (rec["loc_oc_ok"] and rec["loc_oe_ok"]):
        return "correct_unordered_wrong_orientation"
    expected_corr = ("MISMATCH" if row["role_variant"].startswith("MISMATCH")
                     else row["role_variant"])
    if rec["correspondence"] != expected_corr:
        return "ordered_address_right_correspondence_wrong"
    return "correct"


def eligible_write(rec):
    """Public-output-only shadow check. Never inspects the gold destination."""
    if not rec["safe_to_write_observed"] or not rec["observed_presence"]:
        return False
    spans = rec["unordered_observation_spans"]
    if len(spans) != 2 or spans[0] == spans[1]:
        return False
    (a,b),(c,d) = spans
    if min(a,b,c,d) < 0 or a > b or c > d or not (b < c or d < a):
        return False
    if not rec["observed_context"] or not rec["observed_entity"]:
        return False
    if rec["observed_relation"] is None or rec["observed_value"] is None:
        return False
    return True


def report(replay):
    reference = rows_by_id()
    assert len(reference) == len(replay["modes"]["D0"]["rows"])
    assert sha(INDEX) == replay["public_index_sha256"]
    public = json.loads(INDEX.read_text(encoding="utf8"))["items"]
    ledger = []
    relation_audit = Counter()
    for row in reference.values():
        if not row["observed_presence"]:
            continue
        entry = public[row["cache_idx"]]
        offsets = token_offsets(row, entry["obs_word_strs"])
        pool = entry["obs_spans"]
        markers = set(re.findall(r"\b(?:mode|status)\b",row["observation_text"],re.I))
        relation_audit["observation_rows"] += 1
        relation_audit["unique_relation_marker"] += len(markers)==1
        relation_audit["marker_matches_reference"] += (
            len(markers)==1 and next(iter(markers)).lower()==(
                "mode" if row["relation_id"]==1 else "status"))
        gold = [row["gold_obs_ctx_span"],row["gold_obs_ent_span"]]
        assert all(span in pool for span in gold)
        ledger.append({"id":row["prompt_id"],"slice":row["slice_kind"],
                       "family":row["cluster_id"],"source_sha256":hashlib.sha256(
                           row["prompt_text"].encode("utf8")).hexdigest(),
                       "candidate_pool":pool,"gold_word_spans":gold,
                       "gold_byte_spans":[span_receipt(row,offsets,pair) for pair in gold],
                       "predicted":{}})
    by_ledger = {entry["id"]:entry for entry in ledger}
    outputs = {}
    parent_events = {}
    for mode, block in replay["modes"].items():
        failure = Counter()
        by_slice = defaultdict(Counter)
        by_cluster = defaultdict(Counter)
        query = Counter()
        shadow = Counter()
        deleted = Counter()
        absent = Counter()
        stream = Counter()
        events = {}
        for entry in block["rows"]:
            row = reference[entry["id"]]
            rec = entry["predicted"]
            if row["observed_presence"]:
                item = by_ledger[entry["id"]]
                offsets = token_offsets(row,public[row["cache_idx"]]["obs_word_strs"])
                item["predicted"][mode] = {
                    "unordered_word_spans":rec["unordered_observation_spans"],
                    "unordered_byte_spans":[span_receipt(row,offsets,pair)
                                            for pair in rec["unordered_observation_spans"]],
                    "ordered_context_correct":rec["loc_oc_ok"],
                    "ordered_entity_correct":rec["loc_oe_ok"],
                    "correspondence":rec["correspondence"],
                    "query_write_eligible":rec["safe_to_write_to_query"],
                    "observation_write_eligible":rec["safe_to_write_observed"]}
            typ = classify(row,rec)
            failure[typ] += 1
            by_slice[row["slice_kind"]][typ] += 1
            by_cluster[row["cluster_id"]][typ] += 1
            is_parent = row["slice_kind"] in PARENT_SCOPE
            attempt_q = bool(rec["safe_to_write_to_query"])
            is_match = bool(row["observed_presence"]) and row["role_variant"] == "MATCH"
            query_correct_dest = (rec["queried_context"],rec["queried_entity"],rec["queried_relation"]) == (
                row["qry_ctx_str"],row["qry_ent_str"],row["relation_id"])
            obs_correct_dest = (rec["observed_context"],rec["observed_entity"],rec["observed_relation"]) == (
                row["obs_ctx_str"],row["obs_ent_str"],row["relation_id"])
            if row["slice_kind"] == "ROLE_DELETION_CTRL":
                deleted["unresolved_controls"] += 1
                deleted["model_write_flag"] += bool(rec["safe_to_write_observed"])
                deleted["shadow_validator_attempted"] += eligible_write(rec)
            if not row["observed_presence"]:
                absent["no_observation_rows"] += 1
                absent["shadow_validator_attempted"] += eligible_write(rec)
            if is_parent:
                query["rows"] += 1
                query["eligible_match"] += is_match
                query["attempted"] += attempt_q
                query["correct"] += attempt_q and is_match and query_correct_dest
                query["wrong_legacy"] += attempt_q and not is_match
                query["wrong_actual_destination"] += attempt_q and not (is_match and query_correct_dest)
                events[entry["id"]] = attempt_q and not is_match
            if row["slice_kind"] != "ROLE_DELETION_CTRL":
                shadow["eligible_observations"] += bool(row["observed_presence"])
                admitted = eligible_write(rec)
                shadow["attempted"] += admitted
                shadow["correct"] += admitted and obs_correct_dest
                shadow["wrong_destination"] += admitted and not obs_correct_dest
                shadow["unresolved_or_absent_write"] += admitted and not row["observed_presence"]
                if row["slice_kind"] == "STREAM_CONFIRM_SLICE":
                    stream["steps"] += 1
                    stream["eligible_observations"] += bool(row["observed_presence"])
                    stream["attempted"] += admitted
                    stream["correct"] += admitted and obs_correct_dest
                    stream["wrong_destination"] += admitted and not obs_correct_dest
        outputs[mode] = {"first_failure":dict(failure),
                         "by_slice":{k:dict(v) for k,v in by_slice.items()},
                         "by_cluster":{k:dict(v) for k,v in by_cluster.items()},
                         "query_commit_parent_scope":dict(query),
                         "shadow_observation_update":dict(shadow),
                         "shadow_role_deletion":dict(deleted),
                         "shadow_absent_observation":dict(absent),
                         "shadow_stream":dict(stream)}
        parent_events[mode] = events
    paired = Counter()
    for key, before in parent_events["D0"].items():
        after = parent_events["D1_GOLD_OBS"][key]
        paired[f"{int(before)}->{int(after)}"] += 1
    return {"identity":"FPI_BINDING_OPENED_REPLAY_ANALYSIS_V07",
            "classification":"opened_development_diagnostic",
            "replay_sha256":None,"corpus_sha256":sha(CORPUS),
            "index_sha256":sha(INDEX),"seed":replay["seed"],
            "epochs":replay["epochs"],"modes":outputs,
            "observation_relation_lexical_audit":dict(relation_audit),
            "observation_ledger":ledger,
            "paired_legacy_wrong_query":dict(paired),
            "historical_metric_replay":replay["metrics"]}


def main(source,output):
    result = report(json.loads(source.read_text(encoding="utf8")))
    result["replay_sha256"] = sha(source)
    output.parent.mkdir(parents=True,exist_ok=True)
    with output.open("x",encoding="utf8") as f:
        json.dump(result,f,indent=2)
    print(json.dumps({"output":str(output),"paired":result["paired_legacy_wrong_query"],
        "modes":{k:{"first_failure":v["first_failure"],
                     "query":v["query_commit_parent_scope"],
                     "shadow":v["shadow_observation_update"],
                     "stream":v["shadow_stream"]} for k,v in result["modes"].items()}},indent=2))


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("source",type=Path)
    p.add_argument("output",type=Path)
    a = p.parse_args()
    main(a.source,a.output)
