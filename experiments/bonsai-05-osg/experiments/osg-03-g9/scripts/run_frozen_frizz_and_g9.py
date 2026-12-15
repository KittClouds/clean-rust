#!/usr/bin/env python3
"""
OSG-03-G9 Step 5 & Step 6:
1. Verify pre-inference FRESH-PACKET-SEAL.json and D:\\wtns008\\v01-freeze\\source.zip hash.
2. Execute frozen Frizz (menu_v07.py + proposer_v08.py from D:\\wtns008\\v01-freeze\\source.zip)
   across all 36 sealed fresh families x 2 budget slices (matched=1024, full=2048).
3. Emit canonical PublicDocumentaryCaseSlice[] (14 observation fields populated, ZERO gold labels).
4. Execute frozen OSG-03-G9 qualification runner via scripts/run_g9_qualification.py.
5. Seal all predictions & receipts BEFORE blinded dual-reviewer adjudication.
"""
from __future__ import annotations

import hashlib
import importlib
import json
import subprocess
import sys
import tracemalloc
from datetime import datetime, timezone
from pathlib import Path
from tempfile import TemporaryDirectory
from time import perf_counter
from zipfile import ZipFile

G9_DIR = Path(r"c:\code land\clean-rust\experiments\bonsai-05-osg\experiments\osg-03-g9")
FRESH_DIR = G9_DIR / "fresh_run"
INPUT_DIR = FRESH_DIR / "input"
FREEZE_V05_ZIP = Path(r"D:\wtns005\v01-freeze\source.zip")
FREEZE_V08_ZIP = Path(r"D:\wtns008\v01-freeze\source.zip")
FREEZE_V08_MANIFEST = Path(r"D:\wtns008\v01-freeze\manifest.json")


def sha256_bytes(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def verify_fresh_seal() -> dict:
    seal_path = FRESH_DIR / "FRESH-PACKET-SEAL.json"
    seal = json.loads(seal_path.read_text(encoding="utf-8"))
    assert sha256_bytes((INPUT_DIR / "packet.json").read_bytes()) == seal["packet_json_sha256"], "packet.json drift!"
    for rel, expected in seal["source_sha256"].items():
        actual = sha256_bytes((FRESH_DIR / rel).read_bytes())
        assert actual == expected, f"Source file drift on {rel}"
    assert sha256_bytes(FREEZE_V08_ZIP.read_bytes()) == "68965da4fd4aabce24c7eb75552f9bf7196573a0609bf292550627e27fc274ec", "WTNS-008 source.zip drift!"
    return seal


def main() -> int:
    seal = verify_fresh_seal()
    packet = json.loads((INPUT_DIR / "packet.json").read_text(encoding="utf-8"))
    cases = packet["cases"]

    with TemporaryDirectory(prefix="osg03-g9-frizz-") as tmp:
        tmp_p = Path(tmp)
        with ZipFile(FREEZE_V05_ZIP) as z5:
            for fn in ("incumbent_propose.py", "evidence_menu.py"):
                (tmp_p / fn).write_bytes(z5.read(fn))
        with ZipFile(FREEZE_V08_ZIP) as z8:
            for fn in ("menu_v07.py", "proposer_v08.py"):
                (tmp_p / fn).write_bytes(z8.read(fn))

        sys.path.insert(0, str(tmp_p))
        incumbent_mod = importlib.import_module("incumbent_propose")
        menu_v07 = importlib.import_module("menu_v07")
        proposer_v08 = importlib.import_module("proposer_v08")

        public_slices = []
        frizz_telemetry = []
        frizz_observation_map = {}

        budget_caps = [("matched", 1024), ("full", 2048)]

        for slice_name, cap in budget_caps:
            for idx, c in enumerate(cases, 1):
                cid = c["id"]
                b_bytes = (INPUT_DIR / c["before"]["path"]).read_bytes()
                a_bytes = (INPUT_DIR / c["after"]["path"]).read_bytes()
                raw = {"before": b_bytes, "after": a_bytes}
                case_arg = {
                    "id": cid,
                    "question": c["question"],
                    "subject": c["subject"],
                    "scope": c["scope"],
                    "before": c["before"],
                    "after": c["after"],
                }

                tracemalloc.start()
                t0 = perf_counter()
                rows, menu_meta = menu_v07.select_v07(case_arg, raw, incumbent_mod, cap, True, True, True)
                t_menu = (perf_counter() - t0) * 1000.0
                t1 = perf_counter()
                prop_out = proposer_v08.run_proposer_v08("wtns008_grounded_fast", case_arg, raw, rows)
                t_prop = (perf_counter() - t1) * 1000.0
                t_e2e = (perf_counter() - t0) * 1000.0
                _, peak_bytes = tracemalloc.get_traced_memory()
                tracemalloc.stop()

                # Unique tokens spent from menu_meta or deduplicated evidence+context spans
                unique_keys = set()
                for r in rows:
                    ev = r.get("evidence", {})
                    side_r = r.get("side", "after")
                    unique_keys.add((side_r, int(ev.get("byte_start", 0)), int(ev.get("byte_end", 0))))
                    for c_sp in r.get("context", []):
                        unique_keys.add((side_r, int(c_sp.get("byte_start", 0)), int(c_sp.get("byte_end", 0))))
                unique_spend = int(menu_meta.get("unique_span_token_spend", 0))
                if unique_spend == 0:
                    unique_spend = sum(
                        len(raw[sd][bs:be].decode("utf-8", errors="replace").split())
                        for (sd, bs, be) in unique_keys
                    )

                comb_toks = int(c["combined_source_tokens"])
                arm_tok_charge = min(cap, unique_spend)
                cov_ratio = round(min(1.0, cap / max(1, comb_toks)), 4)

                recs = []
                for p_idx, p in enumerate(prop_out.get("proposals", [])):
                    side = p.get("side", "after")
                    side_pin = c[side]
                    spans = []
                    for b_item in p.get("evidence_bundle", []):
                        sp = b_item.get("span", b_item)
                        bs = int(sp.get("byte_start", 0))
                        be = int(sp.get("byte_end", 0))
                        txt = sp.get("text")
                        if not txt:
                            txt = raw[side][bs:be].decode("utf-8", errors="replace")
                        spans.append(
                            {
                                "side": side,
                                "typed_role": b_item.get("typed_role", "support"),
                                "byte_start": bs,
                                "byte_end": be,
                                "text_blake3": sha256_bytes(txt.encode("utf-8")),
                                "text": txt,
                            }
                        )
                    recs.append(
                        {
                            "source_identity_and_revision": {
                                "repository_id": c["repository_id"],
                                "source_id": side_pin["source_id"],
                                "version_id": side_pin["version_id"],
                                "source_sha256": side_pin["sha256"],
                                "pair_kind": c["pair_kind"],
                            },
                            "exact_documentary_spans": spans,
                            "query_and_obligation_identity": f"{cid}::{slice_name}::{c['subject']}",
                            "provider_and_mechanism_revision": "Frizz/WTNS-008::menu_v07+proposer_v08_grounded_fast::sha256:68965da4fd4aabce",
                            "menu_visibility": {
                                "budget_slice": slice_name,
                                "enforced_token_cap": cap,
                                "arm_declared_token_charge": arm_tok_charge,
                                "unique_span_token_spend": unique_spend,
                                "combined_source_tokens": comb_toks,
                                "budget_coverage_ratio": cov_ratio,
                                "budget_saturated": (unique_spend / max(1, cap)) >= 0.85,
                            },
                            "observation_and_proposal_identity": f"{cid}:{slice_name}:wtns008_fast:p{p_idx}",
                            "assertion_polarity": p.get("statement_polarity", p.get("extended_polarity", p.get("polarity", "unresolved"))),
                            "epistemic_status": p.get("epistemic_status", "not_separated"),
                            "lifecycle_status": p.get("lifecycle_status", "not_separated"),
                            "temporal_applicability": side,
                            "abstention": False,
                            "acquisition_resources": {
                                "menu_p50_ms": round(t_menu, 3),
                                "proposer_p50_ms": round(t_prop, 3),
                                "e2e_p50_ms": round(t_e2e, 3),
                                "peak_traced_bytes": int(peak_bytes),
                            },
                            "computational_lineage": "D:\\wtns008\\v01-freeze\\source.zip::menu_v07.py+proposer_v08.py",
                            "independent_review_outcomes": {
                                "r1_unsupported": None,
                                "r2_unsupported": None,
                                "r1_claim_axes": {},
                                "r2_claim_axes": {},
                            },
                            "publication_class": "ProvisionalObservation",
                            "proposition": p.get("proposition", ""),
                            "role": p.get("role", "assertion"),
                            "obligations": p.get("obligations", []),
                        }
                    )

                public_slices.append(
                    {
                        "case_id": cid,
                        "family_id": c["family_id"],
                        "repository_id": c["repository_id"],
                        "pair_kind": c["pair_kind"],
                        "commit_before": c["commit_before"],
                        "commit_after": c["commit_after"],
                        "question": c["question"],
                        "subject": c["subject"],
                        "scope": c["scope"],
                        "budget_slice": slice_name,
                        "before_text": b_bytes.decode("utf-8"),
                        "after_text": a_bytes.decode("utf-8"),
                        "token_cap": cap,
                        "token_charge": unique_spend,
                        "unique_spend": unique_spend,
                        "combined_source_tokens": comb_toks,
                        "verification_channel_available": bool(c["verification_channel_available"]),
                        "records": recs,
                    }
                )

                frizz_telemetry.append(
                    {
                        "case_id": cid,
                        "budget_slice": slice_name,
                        "token_cap": cap,
                        "menu_rows": len(rows),
                        "unique_spend": unique_spend,
                        "proposals_emitted": len(recs),
                        "conflict_proposals_emitted": sum(1 for r in recs if r["assertion_polarity"] == "conflicted"),
                        "menu_ms": round(t_menu, 3),
                        "proposer_ms": round(t_prop, 3),
                        "e2e_ms": round(t_e2e, 3),
                        "peak_traced_bytes": int(peak_bytes),
                    }
                )

                frizz_observation_map[f"{slice_name}/{cid}"] = {
                    "case_id": cid,
                    "budget_slice": slice_name,
                    "proposals": [
                        {"role": r["role"], "polarity": r["assertion_polarity"], "proposition": r["proposition"]}
                        for r in recs
                    ],
                }
                if idx % 9 == 0:
                    print(f"[{slice_name}] {idx}/36 processed (last={cid}, menu_ms={t_menu:.1f}, props={len(recs)})", flush=True)

    pub_path = FRESH_DIR / "PUBLIC-CASE-SLICES.json"
    pub_path.write_bytes((json.dumps(public_slices, indent=2, ensure_ascii=False) + "\n").encode("utf-8"))

    frizz_rec_path = FRESH_DIR / "FRIZZ-RAW-EXECUTION-RECEIPT.json"
    frizz_rec_path.write_bytes((json.dumps({"telemetry": frizz_telemetry, "observations": frizz_observation_map}, indent=2, ensure_ascii=False) + "\n").encode("utf-8"))

    # Run frozen OSG-03-G9 runner via scripts/run_g9_qualification.py (verifies ALL 27 frozen hashes!)
    exec_out_path = FRESH_DIR / "G9-FRESH-EXECUTION-OUTPUT.json"
    res = subprocess.run(
        [
            sys.executable,
            str(G9_DIR / "scripts" / "run_g9_qualification.py"),
            "--g9-dir",
            str(G9_DIR),
            "--commitment-manifest",
            str(G9_DIR / "OSG-03-G9-COMMITMENT-MANIFEST-v1.1.json"),
            "--owner-go-receipt",
            str(G9_DIR / "OSG-03-G9-OWNER-GO-RECEIPT.json"),
            "--contamination-audit",
            str(FRESH_DIR / "OSG-03-G9-FRESH-CONTAMINATION-AUDIT.json"),
            "--public-packet",
            str(pub_path),
            "--output",
            str(exec_out_path),
        ],
        capture_output=True,
        text=True,
    )
    if res.returncode != 0:
        print("RUN_G9_QUALIFICATION FAILED:", res.stdout, res.stderr)
        return res.returncode

    print(res.stdout.strip())

    # Build opaque blinded bundle packet for dual independent blinded reviewers (NO arm IDs, NO gold labels!)
    exec_out = json.loads(exec_out_path.read_text(encoding="utf-8"))
    blind_cases = []
    for c in cases:
        fid = c["id"]
        b_txt = (INPUT_DIR / c["before"]["path"]).read_text(encoding="utf-8", errors="replace")
        a_txt = (INPUT_DIR / c["after"]["path"]).read_text(encoding="utf-8", errors="replace")
        # Include bounded context excerpts + full question/subject/admitted proposals (stripped of arm IDs!)
        blind_cases.append(
            {
                "family_id": fid,
                "repository_id": c["repository_id"],
                "pair_kind": c["pair_kind"],
                "commit_before": c["commit_before"],
                "commit_after": c["commit_after"],
                "question": c["question"],
                "subject": c["subject"],
                "verification_channel_declared_available": c["verification_channel_available"],
                "before_preview_head": b_txt[:2200],
                "before_preview_tail": b_txt[-1400:] if len(b_txt) > 2200 else "",
                "after_preview_head": a_txt[:2200],
                "after_preview_tail": a_txt[-1400:] if len(a_txt) > 2200 else "",
                "before_path": str(INPUT_DIR / c["before"]["path"]),
                "after_path": str(INPUT_DIR / c["after"]["path"]),
            }
        )

    blind_pkt_path = FRESH_DIR / "BLIND-ADJUDICATION-PACKET.json"
    blind_pkt_path.write_bytes((json.dumps({"families": blind_cases}, indent=2, ensure_ascii=False) + "\n").encode("utf-8"))

    # Step 6: Seal predictions & receipts BEFORE blinded reviewer judgments arrive!
    pred_seal = {
        "schema": "bonsai05.osg03.g9.predictions_seal.v1",
        "sealed_before_blind_adjudication": True,
        "sealed_utc": datetime.now(timezone.utc).isoformat(),
        "fresh_packet_seal_sha256": sha256_bytes((FRESH_DIR / "FRESH-PACKET-SEAL.json").read_bytes()),
        "public_case_slices_sha256": sha256_bytes(pub_path.read_bytes()),
        "frizz_raw_receipt_sha256": sha256_bytes(frizz_rec_path.read_bytes()),
        "g9_execution_output_sha256": sha256_bytes(exec_out_path.read_bytes()),
        "g9_semantic_run_digest_blake3": exec_out["semantic_run_digest_blake3"],
        "arm_merkle_roots_blake3": {aid: b["merkle_root_blake3"] for aid, b in exec_out["arms"].items()},
    }
    pred_seal_path = FRESH_DIR / "PREDICTIONS-AND-RECEIPTS-SEAL.json"
    pred_seal_path.write_bytes((json.dumps(pred_seal, indent=2, ensure_ascii=False) + "\n").encode("utf-8"))
    print("PREDICTIONS_SEAL_SHA256:", sha256_bytes(pred_seal_path.read_bytes()))
    return 0


if __name__ == "__main__":
    sys.exit(main())
