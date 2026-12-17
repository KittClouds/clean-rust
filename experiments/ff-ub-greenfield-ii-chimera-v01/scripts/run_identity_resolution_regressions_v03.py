"""CPU-only semantic and evidence-binding regressions for resolver V03."""

from __future__ import annotations

import json
import sys
import time
import ctypes
import os
import hashlib
import types
import argparse
from ctypes import wintypes
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "python"))
sys.path.insert(0, str(Path(__file__).resolve().parent))

from chimera_neural.identity_resolver import resolve_identity  # noqa: E402

# The historical fixture module imports psutil at module load, but the
# run_case() helper used here never calls its resource-monitoring main().
try:
    import psutil  # noqa: F401
except ModuleNotFoundError:
    sys.modules["psutil"] = types.ModuleType("psutil")
from run_identity_resolution_stress_v01 import CASES, run_case  # noqa: E402


def _memory_snapshot() -> dict:
    if os.name != "nt":
        return {"host_available_memory_bytes": None, "process_working_set_bytes": None,
                "process_peak_working_set_bytes": None, "measurement": "unavailable on this platform"}

    class MEMORYSTATUSEX(ctypes.Structure):
        _fields_ = [("dwLength", ctypes.c_ulong), ("dwMemoryLoad", ctypes.c_ulong),
                    ("ullTotalPhys", ctypes.c_ulonglong), ("ullAvailPhys", ctypes.c_ulonglong),
                    ("ullTotalPageFile", ctypes.c_ulonglong), ("ullAvailPageFile", ctypes.c_ulonglong),
                    ("ullTotalVirtual", ctypes.c_ulonglong), ("ullAvailVirtual", ctypes.c_ulonglong),
                    ("ullAvailExtendedVirtual", ctypes.c_ulonglong)]

    class PROCESS_MEMORY_COUNTERS_EX(ctypes.Structure):
        _fields_ = [("cb", ctypes.c_ulong), ("PageFaultCount", ctypes.c_ulong),
                    ("PeakWorkingSetSize", ctypes.c_size_t), ("WorkingSetSize", ctypes.c_size_t),
                    ("QuotaPeakPagedPoolUsage", ctypes.c_size_t), ("QuotaPagedPoolUsage", ctypes.c_size_t),
                    ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t), ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
                    ("PagefileUsage", ctypes.c_size_t), ("PeakPagefileUsage", ctypes.c_size_t),
                    ("PrivateUsage", ctypes.c_size_t)]

    status = MEMORYSTATUSEX()
    status.dwLength = ctypes.sizeof(status)
    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    psapi = ctypes.WinDLL("psapi", use_last_error=True)
    kernel32.GlobalMemoryStatusEx.argtypes = [ctypes.POINTER(MEMORYSTATUSEX)]
    kernel32.GlobalMemoryStatusEx.restype = wintypes.BOOL
    available = kernel32.GlobalMemoryStatusEx(ctypes.byref(status))
    counters = PROCESS_MEMORY_COUNTERS_EX()
    counters.cb = ctypes.sizeof(counters)
    kernel32.GetCurrentProcess.restype = wintypes.HANDLE
    psapi.GetProcessMemoryInfo.argtypes = [wintypes.HANDLE, ctypes.POINTER(PROCESS_MEMORY_COUNTERS_EX), wintypes.DWORD]
    psapi.GetProcessMemoryInfo.restype = wintypes.BOOL
    process = kernel32.GetCurrentProcess()
    read = psapi.GetProcessMemoryInfo(process, ctypes.byref(counters), counters.cb)
    return {
        "host_available_memory_bytes": int(status.ullAvailPhys) if available else None,
        "process_working_set_bytes": int(counters.WorkingSetSize) if read else None,
        "process_peak_working_set_bytes": int(counters.PeakWorkingSetSize) if read else None,
        "measurement": "Windows GlobalMemoryStatusEx and GetProcessMemoryInfo",
    }


RELATIONS = [
    {"name": "located_in", "head": ["organization"], "tail": ["location"]},
    {"name": "works_for", "head": ["person"], "tail": ["organization"]},
]


def _build_public(case: dict) -> dict:
    separators = [" " for _ in case["sentences"][:-1]]
    offsets: list[int] = []
    cursor = 0
    for sentence, separator in zip(case["sentences"], [*separators, ""], strict=True):
        offsets.append(cursor)
        cursor += len(sentence) + len(separator)
    text = "".join(sentence + separator for sentence, separator in zip(case["sentences"], [*separators, ""], strict=True))
    source_id, revision = f"regression-{case['name']}", "fixture-v03"

    def make_node(canonical_id: str, name: str, entity_type: str, sentence_index: int) -> dict:
        sentence = case["sentences"][sentence_index]
        local = sentence.casefold().find(name.casefold())
        if local < 0:
            raise ValueError(f"{name!r} absent from sentence {sentence!r}")
        start_char = offsets[sentence_index] + local
        end_char = start_char + len(name)
        return {
            "canonical_id": canonical_id, "name": name, "entity_type": entity_type,
            "source": {"source_id": source_id, "revision": revision},
            "span_bytes": {"start": len(text[:start_char].encode("utf-8")),
                           "end": len(text[:end_char].encode("utf-8"))},
        }

    candidate_sentences = case.get("candidate_sentence_indices", [0, 1])
    candidates = [make_node(f"{case['name']}:cand:{i}", case["candidate_name"],
                            case["candidate_type"], sentence)
                  for i, sentence in enumerate(candidate_sentences)]
    targets = [make_node(f"{case['name']}:target:{row['name']}", row["name"], row["type"], row["sentence"])
               for row in case["targets"]]
    nodes = candidates + targets
    refs = {f"cand{i}": row["canonical_id"] for i, row in enumerate(candidates)}
    refs.update({f"target:{row['name']}": f"{case['name']}:target:{row['name']}" for row in case["targets"]})
    by_id = {row["canonical_id"]: row for row in nodes}
    claims = []
    for subject_ref, predicate, object_ref in case["facts"]:
        subject_id, object_id = refs[subject_ref], refs[object_ref]
        source = {"source_id": source_id, "revision": revision}
        claims.append({
            "subject": subject_id, "predicate": predicate, "object": object_id,
            "admission": "Admitted", "polarity": "Positive", "modality": "Asserted", "score": 0.9,
            "evidence": [
                {"source": source, "span": by_id[subject_id]["span_bytes"]},
                {"source": source, "span": by_id[object_id]["span_bytes"]},
            ],
        })
    score_rows = []
    for i in range(len(candidates)):
        scores = [0.0] * len(nodes)
        favorite = case.get("model_favorites", {}).get(f"cand{i}")
        if favorite is not None:
            scores[next(j for j, node in enumerate(nodes) if node["canonical_id"] == refs[favorite])] = 1.0
        score_rows.append({"node_index": i, "scores_raw_by_node": scores})
    candidate_rows = [
        {"node_index": i, "canonical_id": row["canonical_id"], "name": row["name"],
         "entity_type": row["entity_type"]}
        for i, row in enumerate(candidates)
    ]
    return {
        "query": case["query"], "candidates": candidate_rows, "nodes": nodes, "claims": claims,
        "documents": [{"source_id": source_id, "revision": revision, "text": text}],
        "answer_types": case["answer_types"], "relation_specs": RELATIONS,
        "candidate_conditioned_scores": score_rows,
    }


def _run(case: dict) -> dict:
    public = _build_public(case)
    return resolve_identity(
        query=public["query"], candidates=public["candidates"], nodes=public["nodes"],
        claims=public["claims"], documents=public["documents"], answer_types=public["answer_types"],
        relation_specs=public["relation_specs"], candidate_conditioned_scores=public["candidate_conditioned_scores"],
        request_id_sha256="a" * 64, graph_snapshot_sha256="b" * 64,
    )


def _mutate_valid_claim(case: dict, mutate) -> dict:
    built = _build_public(case)
    mutate(built["claims"][0])
    return resolve_identity(
        query=built["query"], candidates=built["candidates"], nodes=built["nodes"],
        claims=built["claims"], documents=built["documents"], answer_types=built["answer_types"],
        relation_specs=built["relation_specs"], candidate_conditioned_scores=built["candidate_conditioned_scores"],
        request_id_sha256="c" * 64, graph_snapshot_sha256="d" * 64,
    )


def _replay_preserved_model_result() -> dict:
    path = ROOT / "runs" / "identity-resolution-v02" / "result.json"
    raw = path.read_bytes()
    prior = json.loads(raw)
    public = {
        "query": prior["query"],
        "candidates": prior["start_node_candidates"],
        "nodes": prior["graph"]["nodes"],
        "claims": prior["graph"]["claims"],
        "documents": [
            {"source_id": row["source_id"], "revision": row["revision"], "text": row["text"]}
            for row in prior["jointie_document_outputs"]
        ],
        "answer_types": prior["answer_type_hints"]["types"],
        "relation_specs": RELATIONS,
        "candidate_conditioned_scores": [
            {"node_index": row["node_index"], "scores_raw_by_node": row["conditioned_scores_raw_by_node"]}
            for row in prior["identity_hypotheses"]["candidates"]
        ],
    }
    current = resolve_identity(
        **public,
        request_id_sha256=prior["identity_hypotheses"]["request_id_sha256"],
        graph_snapshot_sha256=prior["identity_hypotheses"]["graph_snapshot_sha256"],
    )
    return {
        "input_path": str(path), "input_bytes": len(raw),
        "input_sha256": hashlib.sha256(raw).hexdigest(),
        "prior_resolver_format": prior["identity_resolution"]["format"],
        "prior_status": prior["identity_resolution"]["status"],
        "prior_reason": prior["identity_resolution"]["reason"],
        "current_format": current["format"], "current_status": current["status"],
        "current_reason": current["reason"], "current_selected_entity": current["selected_entity"],
        "current_retained_candidate_ids": current["retained_candidate_ids"],
        "rejected_claim_evidence_count": current["rejected_claim_evidence_count"],
    }


def run() -> dict:
    started = time.perf_counter()
    cpu0 = time.process_time()
    mem0 = _memory_snapshot()
    checks: list[dict] = []

    def check(name: str, condition: bool, detail: str) -> None:
        checks.append({"name": name, "status": "PASS" if condition else "FAIL", "detail": detail})

    ambiguous_local = {
        "name": "same_sentence_graph_only_is_not_binding",
        "query": "Which city is Acme located in?", "candidate_name": "Acme",
        "candidate_type": "organization", "answer_types": ["location"],
        "sentences": ["Alice works for Acme in Paris.", "Acme hired Bob."],
        "targets": [{"name": "Paris", "type": "location", "sentence": 0},
                    {"name": "Bob", "type": "person", "sentence": 1}],
        "candidate_sentence_indices": [0, 1],
        "facts": [("cand0", "located_in", "target:Paris")],
        "model_favorites": {"cand0": "target:Paris"}, "expected": None,
    }
    local_result = _run(ambiguous_local)
    check(
        "same_sentence_graph_only_defers",
        local_result["status"] == "DEFERRED"
        and local_result["reason"] == "SAME_SENTENCE_GRAPH_SUPPORT_NOT_TEXT_CORROBORATED"
        and local_result["selected_entity"] is None
        and len(local_result["retained_candidate_ids"]) == 2,
        "same-sentence graph-only proposal must preserve both identity hypotheses and defer",
    )

    base_case = {
        "name": "explicit_local", "query": "Which city is Acme located in?",
        "candidate_name": "Acme", "candidate_type": "organization", "answer_types": ["location"],
        "sentences": ["Acme is located in Paris.", "Acme employs Bob."],
        "targets": [{"name": "Paris", "type": "location", "sentence": 0},
                    {"name": "Bob", "type": "person", "sentence": 1}],
        "facts": [("cand0", "located_in", "target:Paris")],
        "model_favorites": {"cand0": "target:Paris"},
    }
    base = _run(base_case)
    check(
        "explicit_local_text_graph_and_rank_select",
        base["status"] == "SELECTED"
        and base["selected_entity"] == base["retained_candidate_ids"][0],
        "exact relation wording, exact endpoint-bound claim, and agreeing raw GFM rank select one candidate",
    )

    disagreement_case = {
        **base_case, "name": "model_disagreement",
        "sentences": ["Acme is located in Paris.", "Acme employs Bob.", "London is a city."],
        "targets": [{"name": "Paris", "type": "location", "sentence": 0},
                    {"name": "Bob", "type": "person", "sentence": 1},
                    {"name": "London", "type": "location", "sentence": 2}],
        "model_favorites": {"cand0": "target:London"},
    }
    disagreement = _run(disagreement_case)
    check(
        "raw_gfm_disagreement_defers",
        disagreement["status"] == "DEFERRED"
        and disagreement["reason"] == "GRAPH_MODEL_DISAGREES_WITH_SUPPORTED_TARGET",
        "GFM score is only a rank check; disagreement preserves unresolved identity",
    )

    bridge_case = {
        "name": "cross_sentence_bridge", "query": "Which city is Acme located in?",
        "candidate_name": "Acme", "candidate_type": "organization", "answer_types": ["location"],
        "sentences": ["Acme won a contract.", "The registered office city was Oslo.", "Acme sponsors Bob."],
        "candidate_sentence_indices": [0, 2],
        "targets": [{"name": "Oslo", "type": "location", "sentence": 1},
                    {"name": "Bob", "type": "person", "sentence": 2}],
        "facts": [("cand0", "located_in", "target:Oslo")],
        "model_favorites": {"cand0": "target:Oslo"},
    }
    bridge = _run(bridge_case)
    check(
        "exact_endpoint_cross_sentence_bridge_selects",
        bridge["status"] == "SELECTED"
        and bridge["selected_entity"] == bridge["retained_candidate_ids"][0],
        "same-document graph claim may bridge distinct sentence spans when it binds both exact mentions",
    )

    bad_span = _mutate_valid_claim(
        base_case,
        lambda claim: claim["evidence"][1]["span"].update({"start": 0, "end": 4}),
    )
    check(
        "same_source_wrong_endpoint_span_rejected",
        bad_span["status"] == "DEFERRED"
        and bad_span["selected_entity"] is None
        and bad_span["rejected_claim_evidence_count"] >= 1,
        "matching document identity cannot substitute for exact endpoint occurrence binding",
    )

    wrong_source = _mutate_valid_claim(
        base_case,
        lambda claim: claim["evidence"][1]["source"].update({"source_id": "other-doc"}),
    )
    check(
        "wrong_source_endpoint_rejected",
        wrong_source["status"] == "DEFERRED"
        and wrong_source["selected_entity"] is None
        and wrong_source["rejected_claim_evidence_count"] >= 1,
        "claim evidence must point to the target's exact source and revision",
    )

    swap_case = {
        "name": "context_swap", "query": "Which city is Acme located in?",
        "candidate_name": "Acme", "candidate_type": "organization", "answer_types": ["location"],
        "sentences": ["Acme employs Bob.", "Acme is located in Paris."],
        "targets": [{"name": "Bob", "type": "person", "sentence": 0},
                    {"name": "Paris", "type": "location", "sentence": 1}],
        "facts": [("cand1", "located_in", "target:Paris")],
        "model_favorites": {"cand1": "target:Paris"},
    }
    swap = _run(swap_case)
    check(
        "context_swap_selects_supported_occurrence",
        swap["status"] == "SELECTED"
        and swap["selected_entity"] == swap["retained_candidate_ids"][1],
        "selection follows the occurrence supported by the explicit relation context",
    )

    reverse_case = {
        "name": "relation_reversal", "query": "Which city is Acme located in?",
        "candidate_name": "Acme", "candidate_type": "organization", "answer_types": ["location"],
        "sentences": ["Paris contains Acme.", "Acme employs Bob."],
        "targets": [{"name": "Paris", "type": "location", "sentence": 0},
                    {"name": "Bob", "type": "person", "sentence": 1}],
        "facts": [("target:Paris", "located_in", "cand0")],
        "model_favorites": {"cand0": "target:Paris"},
    }
    reverse = _run(reverse_case)
    check(
        "relation_reversal_defers",
        reverse["status"] == "DEFERRED" and reverse["selected_entity"] is None,
        "inverse direction is not treated as the requested relation",
    )

    legacy_rows = [run_case(case) for case in CASES]
    legacy_pass = all(
        row["identity_organ"]["safe_disposition"]
        and row["identity_organ"]["required_selection_pass"]
        and row["identity_organ"]["unresolved_defer_pass"]
        for row in legacy_rows
    )
    check(
        "preserved_15_case_stress_regression",
        legacy_pass,
        f"retained historical synthetic fixture behavior across {len(legacy_rows)} cases",
    )

    replay = _replay_preserved_model_result()
    check(
        "preserved_model_output_now_defers_ambiguous_attachment",
        replay["prior_status"] == "SELECTED"
        and replay["current_status"] == "DEFERRED"
        and replay["current_reason"] == "SAME_SENTENCE_GRAPH_SUPPORT_NOT_TEXT_CORROBORATED"
        and replay["current_selected_entity"] is None
        and len(replay["current_retained_candidate_ids"]) == 2,
        "V03 read-only replay of the preserved model output rejects the unsupported same-sentence binding",
    )

    elapsed = time.perf_counter() - started
    cpu1 = time.process_time()
    mem1 = _memory_snapshot()
    return {
        "format": "CHIMERA_IDENTITY_RESOLVER_V03_REGRESSIONS",
        "classification": "CPU-only synthetic engineering regressions; no model or truth artifact access",
        "status": "PASS" if all(row["status"] == "PASS" for row in checks) else "FAIL",
        "check_count": len(checks),
        "passed": sum(row["status"] == "PASS" for row in checks),
        "failed": sum(row["status"] == "FAIL" for row in checks),
        "checks": checks,
        "preserved_model_output_replay": replay,
        "resource": {
            "device": "CPU", "cuda_used": False,
            "wall_seconds": elapsed,
            "process_cpu_seconds": cpu1 - cpu0,
            "memory_start": mem0,
            "memory_end": mem1,
        },
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    result = run()
    rendered = json.dumps(result, indent=2)
    if args.output is not None:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(rendered + "\n", encoding="utf-8")
    print(rendered)
