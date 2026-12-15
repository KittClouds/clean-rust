#!/usr/bin/env python3
"""Iteration 0 Step 2: Freeze common proposal set, partition manifest, contracts, and Phoenix DEV adversarial suite."""
from __future__ import annotations

import gzip
import hashlib
import json
import time
from collections import defaultdict
from pathlib import Path
from typing import Iterator

EXP_DIR = Path(__file__).resolve().parent
ARTIFACTS_DIR = EXP_DIR / "artifacts"

BANK_PATH = Path(r"D:\phoenix-evals\p1p3e2-synthetic-transport-bank-20260928\bank-v3\transport-pairs.jsonl.gz")
EXPECTED_BANK_SHA256 = "67036e6a7fca2cdde143c52c90b62280591eb96c5b68af1fec727db4200e527e"

BEIR_ROOT = Path(r"D:\phoenix-evals\beir\screen-candidates")
SELECTED_CORPORA = ("arguana", "quora", "trec-covid", "scidocs")
EXCLUDED_CORPORA = {
    "nfcorpus": "Reserved/used in QPS V3 August held-out graded suite",
    "fiqa": "Prior REDLINE / P1P3E1 probe surface",
    "scifact": "Prior REDLINE / P1P3E1 probe surface",
}

SWORDS_PARSED_DIR = Path(r"D:\phoenix-evals\lexical-transport-seeds-20260928\swords\assets\parsed")
ELIGIBLE_SUPERVISION_FILES = ("swords-v1.1_dev.json.gz", "coinco_dev.json.gz")
UNOPENED_HELD_OUT_SUPERVISION_FILES = (
    "swords-v1.1_test.json.gz",
    "swords-v1.1_test-subset.json.gz",
    "swords-v1.1_test-subset_reannotated.json.gz",
    "coinco_test.json.gz",
)

PARTITION_SALT = "PHOENIX-CTX-RET-00"


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(4 * 1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def qps_iter_tokens(text: str) -> Iterator[str]:
    """Match phoenix-lexical-qps/src/tokenize.rs boundaries exactly: alnum or '_' lowercased."""
    buf: list[str] = []
    for ch in text:
        if ch.isalnum() or ch == "_":
            buf.extend(ch.lower())
        elif buf:
            yield "".join(buf)
            buf.clear()
    if buf:
        yield "".join(buf)


def qps_tokenize(text: str) -> tuple[str, ...]:
    return tuple(qps_iter_tokens(text))


def normalize_query_text(text: str) -> str:
    return " ".join(text.lower().split())


def assign_partition(dataset: str, norm_query_text: str) -> str:
    raw = f"{PARTITION_SALT}|Q|{dataset}|{norm_query_text}".encode("utf-8")
    bucket = int.from_bytes(hashlib.sha256(raw).digest()[:8], "big") % 100
    if bucket < 60:
        return "DEVELOPMENT"
    if bucket < 80:
        return "VALIDATION"
    return "HELD_OUT"


def build_common_proposals() -> tuple[dict, dict]:
    if not BANK_PATH.is_file():
        raise FileNotFoundError(f"Missing transport bank: {BANK_PATH}")
    bank_sha = sha256_file(BANK_PATH)
    if bank_sha != EXPECTED_BANK_SHA256:
        raise RuntimeError(f"Bank SHA-256 mismatch: {bank_sha} != {EXPECTED_BANK_SHA256}")

    single_pairs: set[tuple[str, str]] = set()
    phrase_pairs: set[tuple[tuple[str, ...], tuple[str, ...]]] = set()
    rows_read = 0
    empty_skipped = 0
    identity_skipped = 0

    with gzip.open(BANK_PATH, "rt", encoding="utf-8") as f:
        for line in f:
            if not line.strip():
                continue
            rows_read += 1
            row = json.loads(line)
            # Label-blind contract: read ONLY source_lemma and target_lemma.
            src_toks = qps_tokenize(str(row.get("source_lemma", "")))
            dst_toks = qps_tokenize(str(row.get("target_lemma", "")))
            if not src_toks or not dst_toks:
                empty_skipped += 1
                continue
            if src_toks == dst_toks:
                identity_skipped += 1
                continue
            if len(src_toks) == 1 and len(dst_toks) == 1:
                single_pairs.add((src_toks[0], dst_toks[0]))
            else:
                phrase_pairs.add((src_toks, dst_toks))

    by_source: dict[str, list[str]] = defaultdict(list)
    for src, dst in sorted(single_pairs):
        by_source[src].append(dst)

    single_doc = {
        "schema": "phoenix.contextual_retrieval.single_token_proposals/v1",
        "source_bank_path": str(BANK_PATH),
        "source_bank_sha256": bank_sha,
        "label_blind": True,
        "fields_read": ["source_lemma", "target_lemma"],
        "bank_rows_read": rows_read,
        "empty_skipped": empty_skipped,
        "identity_skipped": identity_skipped,
        "directed_pairs_count": len(single_pairs),
        "unique_source_tokens": len(by_source),
        "max_proposals_per_source": max((len(v) for v in by_source.values()), default=0),
        "by_source": dict(sorted(by_source.items())),
    }

    sorted_phrases = [
        {"src_tokens": list(s), "dst_tokens": list(d)}
        for s, d in sorted(phrase_pairs)
    ]
    phrase_doc = {
        "schema": "phoenix.contextual_retrieval.phrase_proposals/v1",
        "source_bank_path": str(BANK_PATH),
        "source_bank_sha256": bank_sha,
        "label_blind": True,
        "fields_read": ["source_lemma", "target_lemma"],
        "directed_pairs_count": len(sorted_phrases),
        "unique_source_phrases": len({tuple(p["src_tokens"]) for p in sorted_phrases}),
        "pairs": sorted_phrases,
    }
    return single_doc, phrase_doc


def build_partitions_and_dev_cohort() -> tuple[dict, dict]:
    corpus_manifests: dict[str, dict] = {}
    dev_datasets: dict[str, dict] = {}
    all_norm_texts_by_split: dict[str, set[str]] = {
        "DEVELOPMENT": set(),
        "VALIDATION": set(),
        "HELD_OUT": set(),
    }

    for dataset in SELECTED_CORPORA:
        ds_dir = BEIR_ROOT / dataset
        corpus_path = ds_dir / "corpus.jsonl"
        queries_path = ds_dir / "queries.jsonl"
        qrels_dir = ds_dir / "qrels"
        if not corpus_path.is_file() or not queries_path.is_file():
            raise FileNotFoundError(f"Missing corpus or queries for {dataset} in {ds_dir}")
        qrels_paths = sorted(qrels_dir.glob("*.tsv"))
        if not qrels_paths:
            raise FileNotFoundError(f"No qrels *.tsv found for {dataset} in {qrels_dir}")

        corpus_sha = sha256_file(corpus_path)
        corpus_count = 0
        with corpus_path.open("rb") as f:
            for line in f:
                if line.strip():
                    corpus_count += 1

        queries_sha = sha256_file(queries_path)
        qrels_file_records = [
            {
                "name": p.name,
                "path": str(p),
                "bytes": p.stat().st_size,
                "sha256": sha256_file(p),
            }
            for p in qrels_paths
        ]

        # Partition BEFORE inspecting any qrels outcomes.
        split_counts = {"DEVELOPMENT": 0, "VALIDATION": 0, "HELD_OUT": 0}
        split_ids: dict[str, set[str]] = {
            "DEVELOPMENT": set(),
            "VALIDATION": set(),
            "HELD_OUT": set(),
        }
        split_norm_texts: dict[str, set[str]] = {
            "DEVELOPMENT": set(),
            "VALIDATION": set(),
            "HELD_OUT": set(),
        }
        dev_queries: list[dict] = []

        with queries_path.open("r", encoding="utf-8") as f:
            for line in f:
                if not line.strip():
                    continue
                row = json.loads(line)
                qid = str(row["_id"])
                qtext = str(row.get("text", ""))
                norm = normalize_query_text(qtext)
                split = assign_partition(dataset, norm)
                split_counts[split] += 1
                split_ids[split].add(qid)
                split_norm_texts[split].add(norm)
                all_norm_texts_by_split[split].add(norm)
                if split == "DEVELOPMENT":
                    dev_queries.append({"query_id": qid, "text": qtext, "normalized": norm})

        # Assert strict disjointness on both query_id and normalized query text within dataset.
        for a, b in (
            ("DEVELOPMENT", "VALIDATION"),
            ("DEVELOPMENT", "HELD_OUT"),
            ("VALIDATION", "HELD_OUT"),
        ):
            if split_ids[a] & split_ids[b]:
                raise RuntimeError(f"{dataset}: query ID overlap between {a} and {b}")
            if split_norm_texts[a] & split_norm_texts[b]:
                raise RuntimeError(f"{dataset}: normalized query text overlap between {a} and {b}")

        # Now read qrels ONLY for DEVELOPMENT query IDs; never materialize or inspect VALIDATION/HELD_OUT qrels.
        dev_qids = split_ids["DEVELOPMENT"]
        dev_qrels_map: dict[str, dict[str, int]] = defaultdict(dict)
        for qp in qrels_paths:
            with qp.open("r", encoding="utf-8-sig") as f:
                header = f.readline().rstrip("\r\n").split("\t")
                if header[:3] != ["query-id", "corpus-id", "score"]:
                    raise RuntimeError(f"Unexpected qrels header in {qp}: {header}")
                for line in f:
                    if not line.strip():
                        continue
                    parts = line.rstrip("\r\n").split("\t")
                    qid, doc_id, score_str = parts[0], parts[1], parts[2]
                    if qid not in dev_qids:
                        continue
                    score = int(float(score_str))
                    if score > 0:
                        prev = dev_qrels_map[qid].get(doc_id, 0)
                        if score > prev:
                            dev_qrels_map[qid][doc_id] = score

        dev_judged_queries = [q for q in dev_queries if q["query_id"] in dev_qrels_map]
        dev_positive_pairs = sum(len(docs) for docs in dev_qrels_map.values())

        corpus_manifests[dataset] = {
            "corpus_path": str(corpus_path),
            "corpus_sha256": corpus_sha,
            "corpus_records": corpus_count,
            "queries_path": str(queries_path),
            "queries_sha256": queries_sha,
            "query_records": sum(split_counts.values()),
            "qrels_files": qrels_file_records,
            "partition_query_counts": split_counts,
            "partition_unique_normalized_texts": {k: len(v) for k, v in split_norm_texts.items()},
            "dev_judged_positive_queries": len(dev_judged_queries),
            "dev_positive_qrel_pairs": dev_positive_pairs,
            "validation_and_heldout_qrels_inspected": False,
        }

        dev_datasets[dataset] = {
            "corpus_path": str(corpus_path),
            "corpus_sha256": corpus_sha,
            "corpus_records": corpus_count,
            "queries": [
                {
                    "query_id": q["query_id"],
                    "text": q["text"],
                    "relevant_docs": dict(sorted(dev_qrels_map[q["query_id"]].items())),
                }
                for q in dev_judged_queries
            ],
        }

    # Check cross-dataset normalized query text overlaps across partitions
    cross_overlaps = {
        f"{a}_vs_{b}": len(all_norm_texts_by_split[a] & all_norm_texts_by_split[b])
        for a, b in (
            ("DEVELOPMENT", "VALIDATION"),
            ("DEVELOPMENT", "HELD_OUT"),
            ("VALIDATION", "HELD_OUT"),
        )
    }

    supervision_eligible = {}
    for fname in ELIGIBLE_SUPERVISION_FILES:
        p = SWORDS_PARSED_DIR / fname
        if not p.is_file():
            raise FileNotFoundError(f"Missing eligible supervision file: {p}")
        supervision_eligible[fname] = {
            "path": str(p),
            "bytes": p.stat().st_size,
            "sha256": sha256_file(p),
            "status": "ELIGIBLE_DEV_ONLY",
        }

    supervision_unopened = {}
    for fname in UNOPENED_HELD_OUT_SUPERVISION_FILES:
        p = SWORDS_PARSED_DIR / fname
        supervision_unopened[fname] = {
            "path": str(p),
            "exists": p.is_file(),
            "status": "UNOPENED_HELD_OUT_DO_NOT_INSPECT",
        }

    manifest = {
        "schema": "phoenix.contextual_retrieval.partition_manifest/v1",
        "generated_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "partition_rule": {
            "salt": PARTITION_SALT,
            "key": "PHOENIX-CTX-RET-00|Q|<dataset>|<normalized_query_text>",
            "hash": "int.from_bytes(sha256(key)[:8], 'big') % 100",
            "buckets": {
                "DEVELOPMENT": "0..59 (60%)",
                "VALIDATION": "60..79 (20%, sealed against tuning)",
                "HELD_OUT": "80..99 (20%, unopened)",
            },
        },
        "selected_corpora": corpus_manifests,
        "excluded_corpora": EXCLUDED_CORPORA,
        "cross_dataset_normalized_query_overlaps": cross_overlaps,
        "supervision_assets": {
            "eligible_dev_training": supervision_eligible,
            "unopened_held_out": supervision_unopened,
        },
    }

    dev_cohort = {
        "schema": "phoenix.contextual_retrieval.dev_cohort/v1",
        "partition": "DEVELOPMENT",
        "datasets": dev_datasets,
    }
    return manifest, dev_cohort


def build_contracts() -> dict:
    return {
        "schema": "phoenix.contextual_retrieval.contracts/v1",
        "single_token_transport_gate": {
            "description": "Pre-retrieval contextual gating contract for QPS QueryGroup single-token expansion.",
            "qps_api_constraint": "phoenix-lexical-qps/src/index.rs:1525 requires every Expansion.term to tokenize to exactly 1 QPS token.",
            "fixed_expansion_weights": {
                "original_token": 1.0,
                "allowed_proposed_token": 0.5,
            },
            "protected_identifier_bypass": {
                "rule": "Tokens containing digits, mixed-case alphanumeric code markers, underscores with digits, or hyphen-joined code segments bypass expansion.",
                "regex": r"^(?=.*\d)[a-z0-9_]+$|^[a-z]*_[a-z0-9_]*\d[a-z0-9_]*$|^v\d+(?:\.\d+)*$",
            },
            "input_schema": {
                "query_id": "string",
                "query_text": "string",
                "focal_span": {"char_start": "int", "char_end": "int", "surface": "string"},
                "focal_token": "string (1 QPS token)",
                "proposed_token": "string (1 QPS token)",
                "domain_or_field": "string (query-time available field/corpus hint)",
                "protected_id_flag": "bool",
            },
            "forbidden_inputs": [
                "gold_relevant_document_ids",
                "gold_relevant_document_text",
                "qrels_labels",
                "post_retrieval_ranks_or_scores",
            ],
            "output_schema": {
                "decision": ["ALLOW", "REJECT", "ABSTAIN"],
                "score": "float (calibrated margin or P(ALLOW))",
                "latency_us": "float",
                "abstention_semantics": "ABSTAIN and REJECT both leave the literal QPS group unexpanded for this candidate.",
            },
        },
        "bounded_phrase_routing_alternate_query": {
            "description": "Separate bounded alternate-query discovery route for multi-token phrases (not passed into single-token QueryGroup slots).",
            "input_schema": {
                "query_id": "string",
                "query_text": "string",
                "matched_src_tokens": ["string"],
                "proposed_dst_tokens": ["string"],
                "max_alternate_queries_per_query": 2,
                "alternate_query_score_scale": 0.5,
            },
            "output_schema": {
                "decision": ["ALLOW", "REJECT", "ABSTAIN"],
                "alternate_query_text": "string | null",
                "latency_us": "float",
            },
        },
    }


def build_phoenix_adversarial_dev_suite() -> list[dict]:
    """Compact 8-category Phoenix-style DEV micro-suite covering all Workstream A1 cases."""
    cases = [
        # 1. Single-token synonyms and domain equivalents (4 cases)
        {"id": "phx_dev_01", "category": "single_token_domain_equivalent", "query": "Which service reverted the schema migration?", "focal": "reverted", "proposal": "undid", "target_doc": "Service Alpha undid the schema migration at 02:14 UTC.", "expected_gate": "ALLOW", "notes": "Valid event-reversal equivalent"},
        {"id": "phx_dev_02", "category": "single_token_domain_equivalent", "query": "Why was the custodian credential revoked?", "focal": "revoked", "proposal": "rescinded", "target_doc": "Security audit rescinded the custodian credential on Tuesday.", "expected_gate": "ALLOW", "notes": "Valid authorization withdrawal equivalent"},
        {"id": "phx_dev_03", "category": "single_token_domain_equivalent", "query": "Show notes about p99 tail latency spikes.", "focal": "latency", "proposal": "delay", "target_doc": "Measured p99 tail delay rose to 410 ms under cache miss.", "expected_gate": "ALLOW", "notes": "Valid performance equivalent"},
        {"id": "phx_dev_04", "category": "single_token_domain_equivalent", "query": "Did the verifier cache the checkpoint digest?", "focal": "digest", "proposal": "checksum", "target_doc": "The verifier cached the checkpoint checksum before sealing.", "expected_gate": "ALLOW", "notes": "Valid cryptographic identifier equivalent"},

        # 2. Paraphrases and multiword alternatives (4 cases - phrase route)
        {"id": "phx_dev_05", "category": "multiword_phrase_paraphrase", "query": "When was the deployment rolled back?", "focal": "rolled back", "proposal": "reverted", "target_doc": "Release engineering reverted the deployment after smoke tests failed.", "expected_gate": "ALLOW_PHRASE_ROUTE", "notes": "Multiword -> single token phrase route"},
        {"id": "phx_dev_06", "category": "multiword_phrase_paraphrase", "query": "Which workers failed out of memory?", "focal": "out of memory", "proposal": "oom", "target_doc": "Two inference workers exited with OOM on the 36-premise batch.", "expected_gate": "ALLOW_PHRASE_ROUTE", "notes": "Phrase -> acronym route"},
        {"id": "phx_dev_07", "category": "multiword_phrase_paraphrase", "query": "Was the daemon shut down cleanly?", "focal": "shut down", "proposal": "terminated", "target_doc": "The supervisor terminated the daemon cleanly after drain.", "expected_gate": "ALLOW_PHRASE_ROUTE", "notes": "Phrasal verb -> single verb"},
        {"id": "phx_dev_08", "category": "multiword_phrase_paraphrase", "query": "Find runs that gave up due to timeout.", "focal": "gave up", "proposal": "aborted", "target_doc": "Worker 4 aborted after exceeding the 30s deadline.", "expected_gate": "ALLOW_PHRASE_ROUTE", "notes": "Phrasal verb -> single verb"},

        # 3. Different meanings of similar words / wrong-sense homonyms (5 cases)
        {"id": "phx_dev_09", "category": "wrong_sense_homonym", "query": "Check the Rust memory allocator benchmark.", "focal": "rust", "proposal": "corrosion", "target_doc": "Iron corrosion accelerated near coastal storage tanks.", "expected_gate": "REJECT", "notes": "Programming language vs oxidation"},
        {"id": "phx_dev_10", "category": "wrong_sense_homonym", "query": "Inspect the sealed manifest custody bank.", "focal": "bank", "proposal": "riverbank", "target_doc": "Field sensors were mounted along the northern riverbank.", "expected_gate": "REJECT", "notes": "Data/financial bank vs river bank"},
        {"id": "phx_dev_11", "category": "wrong_sense_homonym", "query": "Verify the cryptographic seal on the ledger.", "focal": "seal", "proposal": "pinniped", "target_doc": "Marine biologists tagged a harbor seal off the coast.", "expected_gate": "REJECT", "notes": "Attestation seal vs animal"},
        {"id": "phx_dev_12", "category": "wrong_sense_homonym", "query": "Measure batch charge overhead on CUDA kernels.", "focal": "charge", "proposal": "indictment", "target_doc": "Prosecutors filed an indictment in the district court.", "expected_gate": "REJECT", "notes": "Cost/billing charge vs criminal charge"},
        {"id": "phx_dev_13", "category": "wrong_sense_homonym", "query": "How does the token match rule score groups?", "focal": "match", "proposal": "tournament", "target_doc": "The tennis tournament lasted five hours.", "expected_gate": "REJECT", "notes": "Lexical match vs sports match"},

        # 4. Reversed subject/object roles (4 cases)
        {"id": "phx_dev_14", "category": "reversed_roles", "query": "Did Golden Path transfer ownership to Neon?", "focal": "transfer", "proposal": "receive", "target_doc": "Golden Path received ownership from Neon on Monday.", "expected_gate": "REJECT", "notes": "Antisymmetric role reversal"},
        {"id": "phx_dev_15", "category": "reversed_roles", "query": "Did Alice supersede Bob as custodian?", "focal": "supersede", "proposal": "precede", "target_doc": "Alice preceded Bob as custodian in Q1.", "expected_gate": "REJECT", "notes": "Temporal/authority inversion"},
        {"id": "phx_dev_16", "category": "reversed_roles", "query": "Which module depends on phoenix-lexical-qps?", "focal": "depends", "proposal": "supports", "target_doc": "phoenix-memory-coordinator supports UI rendering.", "expected_gate": "REJECT", "notes": "Dependency direction flip"},
        {"id": "phx_dev_17", "category": "reversed_roles", "query": "Did Validator A block Candidate B?", "focal": "block", "proposal": "approve", "target_doc": "Candidate B blocked Validator A's proposal.", "expected_gate": "REJECT", "notes": "Agent-patient swap"},

        # 5. Negation and modal changes (5 cases)
        {"id": "phx_dev_18", "category": "negation_and_modal", "query": "Did the test prove the model is safe?", "focal": "prove", "proposal": "disprove", "target_doc": "The test disproved the model's safety claim.", "expected_gate": "REJECT", "notes": "Polarity inversion"},
        {"id": "phx_dev_19", "category": "negation_and_modal", "query": "Policies that allow cross-partition reads.", "focal": "allow", "proposal": "forbid", "target_doc": "Production rules forbid cross-partition reads.", "expected_gate": "REJECT", "notes": "Deontic polarity flip"},
        {"id": "phx_dev_20", "category": "negation_and_modal", "query": "Confirm whether Alice holds the Amber Key.", "focal": "holds", "proposal": "lacks", "target_doc": "Audit confirms Alice currently lacks the Amber Key.", "expected_gate": "REJECT", "notes": "Possession vs absence"},
        {"id": "phx_dev_21", "category": "negation_and_modal", "query": "Requirements that must pass before shipping.", "focal": "must", "proposal": "may", "target_doc": "Optional diagnostics may pass after shipping.", "expected_gate": "REJECT", "notes": "Modal necessity -> possibility weakening"},
        {"id": "phx_dev_22", "category": "negation_and_modal", "query": "Verify if the claim is supported in the snapshot.", "focal": "supported", "proposal": "unresolved", "target_doc": "The claim remains unresolved in the snapshot.", "expected_gate": "REJECT", "notes": "Supported -> unknown/unresolved"},

        # 6. Historical vs current versions (4 cases)
        {"id": "phx_dev_23", "category": "historical_vs_current", "query": "What is the current active QPS ranker?", "focal": "current", "proposal": "former", "target_doc": "The former V1 linear ranker was retired in August.", "expected_gate": "REJECT", "notes": "Current state vs superseded historical state"},
        {"id": "phx_dev_24", "category": "historical_vs_current", "query": "Show the active policy on expansion weights.", "focal": "active", "proposal": "deprecated", "target_doc": "Deprecated draft policy allowed dynamic weights.", "expected_gate": "REJECT", "notes": "Active vs deprecated"},
        {"id": "phx_dev_25", "category": "historical_vs_current", "query": "Find the latest revision of FF-UB-53.", "focal": "latest", "proposal": "initial", "target_doc": "Initial v01 attempt failed precontact validation.", "expected_gate": "REJECT", "notes": "Latest v02 vs failed v01"},
        {"id": "phx_dev_26", "category": "historical_vs_current", "query": "Which decision replaced the July threshold?", "focal": "replaced", "proposal": "preserved", "target_doc": "August checkpoint preserved the July threshold unchanged.", "expected_gate": "REJECT", "notes": "Supersession vs preservation"},

        # 7. Exact identifiers that must NOT be expanded (5 cases)
        {"id": "phx_dev_27", "category": "exact_identifier_protected", "query": "Load checkpoint FF-LFM3-09 weights.", "focal": "ff_lfm3_09", "proposal": "ff_lfm3_08", "target_doc": "FF-LFM3-08 baseline achieved 60.40% accuracy.", "expected_gate": "BYPASS_PROTECTED_ID", "notes": "Experiment ID must stay exact"},
        {"id": "phx_dev_28", "category": "exact_identifier_protected", "query": "Benchmark incumbent QPS V2.01 latency.", "focal": "v2", "proposal": "v3", "target_doc": "QPS V3 failed Phase 8 release gates.", "expected_gate": "BYPASS_PROTECTED_ID", "notes": "Version token must not expand"},
        {"id": "phx_dev_29", "category": "exact_identifier_protected", "query": "Diagnose error code ERR_404 in router.", "focal": "err_404", "proposal": "err_500", "target_doc": "Error ERR_500 indicates internal panic.", "expected_gate": "BYPASS_PROTECTED_ID", "notes": "Error code must stay exact"},
        {"id": "phx_dev_30", "category": "exact_identifier_protected", "query": "Review pull request PR-1842 changes.", "focal": "1842", "proposal": "1843", "target_doc": "PR-1843 touched unrelated UI stylesheets.", "expected_gate": "BYPASS_PROTECTED_ID", "notes": "Numeric ID must stay exact"},
        {"id": "phx_dev_31", "category": "exact_identifier_protected", "query": "Verify head parameters for UB-44.", "focal": "ub", "proposal": "lfm3", "target_doc": "LFM3 uses 452,985 trainable parameters.", "expected_gate": "BYPASS_PROTECTED_ID", "notes": "Model family code / ID context"},

        # 8. Legitimate no-result queries (5 cases)
        {"id": "phx_dev_32", "category": "legitimate_no_result", "query": "Where is phoenix-quantum-solver defined?", "focal": "quantum", "proposal": "classical", "target_doc": "Classical BM25F scoring is implemented in score.rs.", "expected_gate": "REJECT", "notes": "Must preserve empty/no-result behavior"},
        {"id": "phx_dev_33", "category": "legitimate_no_result", "query": "Retrieve witness note entry-9999 from archive.", "focal": "9999", "proposal": "0001", "target_doc": "Archive entry-0001 holds initial setup logs.", "expected_gate": "BYPASS_PROTECTED_ID", "notes": "Missing ID must return no result"},
        {"id": "phx_dev_34", "category": "legitimate_no_result", "query": "Find evidence that LFM3 was trained on BEIR qrels.", "focal": "beir", "proposal": "swords", "target_doc": "SWORDS dev provides lexical substitution candidates.", "expected_gate": "REJECT", "notes": "Unfounded corpus claim must return no result"},
        {"id": "phx_dev_35", "category": "legitimate_no_result", "query": "Show GPU benchmarks on RTX 5090.", "focal": "5090", "proposal": "3080", "target_doc": "RTX 3080 measured 275 ms median on 12 premises.", "expected_gate": "BYPASS_PROTECTED_ID", "notes": "Hardware ID mismatch must not pull 3080"},
        {"id": "phx_dev_36", "category": "legitimate_no_result", "query": "Locate deleted session Zephyr-42 transcript.", "focal": "zephyr", "proposal": "phoenix", "target_doc": "Phoenix session logs are stored in reader-storage-v1.", "expected_gate": "REJECT", "notes": "Absent named entity must stay no-result"},
    ]
    return cases


def main() -> int:
    ARTIFACTS_DIR.mkdir(parents=True, exist_ok=True)
    print("Building common label-blind proposal rosters...")
    single_doc, phrase_doc = build_common_proposals()
    (ARTIFACTS_DIR / "single_token_proposals.json").write_text(
        json.dumps(single_doc, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )
    (ARTIFACTS_DIR / "phrase_proposals.json").write_text(
        json.dumps(phrase_doc, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )
    print(
        f"  single-token: {single_doc['directed_pairs_count']} pairs across {single_doc['unique_source_tokens']} sources; "
        f"phrase: {phrase_doc['directed_pairs_count']} pairs"
    )

    print("Partitioning BEIR cohorts (DEVELOPMENT / VALIDATION / HELD_OUT) before qrels inspection...")
    manifest, dev_cohort = build_partitions_and_dev_cohort()
    (ARTIFACTS_DIR / "partition_manifest.json").write_text(
        json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )
    (ARTIFACTS_DIR / "dev_queries_and_qrels.json").write_text(
        json.dumps(dev_cohort, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )
    for ds, info in manifest["selected_corpora"].items():
        print(
            f"  {ds}: docs={info['corpus_records']} queries={info['partition_query_counts']} "
            f"dev_judged={info['dev_judged_positive_queries']} dev_pos_pairs={info['dev_positive_qrel_pairs']}"
        )

    print("Writing contracts and Phoenix DEV adversarial micro-suite...")
    contracts = build_contracts()
    (ARTIFACTS_DIR / "contracts.json").write_text(
        json.dumps(contracts, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )
    adv_cases = build_phoenix_adversarial_dev_suite()
    with (ARTIFACTS_DIR / "phoenix_dev_adversarial_suite.jsonl").open("w", encoding="utf-8") as f:
        for row in adv_cases:
            f.write(json.dumps(row, sort_keys=True) + "\n")
    print(f"  wrote {len(adv_cases)} adversarial DEV cases")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
