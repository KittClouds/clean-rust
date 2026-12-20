from __future__ import annotations

import hashlib
import json
import shutil
from pathlib import Path

D = Path(__file__).resolve().parent


def sha(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


p1 = D / "run-01/N05-RECEIPT.json"
p2 = D / "run-02/N05-RECEIPT.json"
b1, b2 = p1.read_bytes(), p2.read_bytes()
if b1 != b2:
    raise SystemExit("independent N05 receipts differ")
shutil.copyfile(p1, D / "N05-RECEIPT.json")
receipt_sha = sha(D / "N05-RECEIPT.json")
(D / "N05-RECEIPT.json.sha256").write_text(
    receipt_sha + "  N05-RECEIPT.json\n", encoding="ascii"
)
(D / "N05-DETERMINISM-CHECK.txt").write_text(
    "N05-G6 PASS\n"
    f"run-01 sha256: {sha(p1)}\n"
    f"run-02 sha256: {sha(p2)}\n"
    f"byte_identical: {str(b1 == b2).lower()}\n"
    f"promoted receipt sha256: {receipt_sha}\n",
    encoding="ascii",
)

timing = {
    "schema": "northstar-n05-timing-sidecar-v1",
    "status": "NOT_MEASURED",
    "reason": "N0.5 is a read-only closure audit; no timing claim or quiet-host economics gate was requested.",
    "timings": None,
    "qualification": "HOLD",
}
(D / "N05-TIMING-SIDECAR.json").write_text(
    json.dumps(timing, sort_keys=True, indent=2) + "\n", encoding="utf-8"
)

log = """Northstar N0.5 verification log
Scope: Orraea-Odin/mnemosyne-bc01/attempts/n05 only for generated files.
No Odin build was required; this is a read-only data and contract audit.

PASS: holdout map resolves 20/20 corpus directories to DEV_CERTIFIED; 12 reserved ranges; zero intersections.
PASS: no Phase13 or Phase13r payload opened; sealed holdout evidence read as metadata only.
PASS: all 200 allowlisted TSV file bindings re-hashed; 3,914,715,260 bytes; 0 mismatches.
PASS: all 439 columns in 10 schemas assigned one of the four required classes; 0 pre-event fields admitted and 0 unverified lookahead fields admitted.
PASS: dev-only census preserves nulls and typed states; no missing-to-zero coercion.
PASS: US500/DE40 ATR arithmetic identity checked with decimal serialization envelopes.
PASS: a008 candidate is 7 whole windows, 70 TSV files; 4 KiB payload cap; 264,290 payload chunks; no holdout overlap.
PASS: inherited a007 G0 preflight 233/233; a007 source manifest 45/45; a007 artifact manifest 42/42; cbwa-v2 a007 manifest identity exact.
PASS: run-01 and run-02 receipt JSONs compare byte-identically.
LIMIT: pre-Observe local MasterController source is untracked and not in pinned OSV1 release; no candidate pre-event field is admitted until producer and invocation-availability binding is restored.
LIMIT: the requested index-fund-prototype/docs/NORTHSTAR_SINGULAR_AUTHORITY.md path is absent; the canonical authority note in northstar-singular-authority/docs was used and hash-bound.
LIMIT: the earlier N0 sample-file list was not retained; the phase10.5 map now certifies every furnace directory as DEV_CERTIFIED with zero reserved overlap.
No fitting, model evaluation, inference, publication, commits, or data writes occurred.
"""
(D / "BUILD-TEST-LOG.txt").write_text(log, encoding="utf-8")

results = """# Northstar N0.5 Read-Only Closure Audit

**Disposition:** completed with a producer/source pin limit; authority remains `proposed`, scientific qualification `HOLD`.

## Holdout lock and source authority

The Phase 10.5 partition manifest classifies all 20 current `furnace/corpus` directories as `RG2_EXPLORATORY`/`DEV_CERTIFIED` and lists 12 `FUTURE_HOLDOUT` ranges (`partition_manifest.tsv`, lines 2–33). The Phase 10.5 exit gate is PASS, binds corpus SHA-256 `9cbad8545db23cba7ccea2bd062aeba700597deb4be19cecbb74647f65ef8413`, and says holdout access fails closed. Phase 11 and Phase 12 receipts bind the same corpus digest; Phase 12 states the reserved holdout was not accessed. N05 read no reserved or unmapped payload: 200 development TSVs were rehashed, 3,914,715,260 bytes, with zero binding mismatches.

Phase 13 verification A/B and Phase 13r recovery A/B were inspected as sealed run metadata only. Their holdout payloads were not opened. The earlier N0 sample-file list was not retained; after the authoritative map, all directories represented in the furnace corpus are certified development runs with zero reserved overlap.

The requested `index-fund-prototype/docs/NORTHSTAR_SINGULAR_AUTHORITY.md` path is absent. The canonical note at `northstar-singular-authority/docs/NORTHSTAR_SINGULAR_AUTHORITY.md` was hash-bound instead; the requested index-fund copy of `research/auction-parity/PHASE12_CHECKPOINT.md` and RG2 parity receipt were available and inspected. The holdout decision itself is grounded in the Phase 10.5 manifest and exit gate.

## Causal clock

All 439 columns across 10 schemas are classified: 85 candidate pre-event features, 31 context-frame fields, 113 delayed outcomes/labels, and 210 identifiers/provenance fields. Zero candidate pre-event fields are admitted, and zero unverified lookahead fields are admitted. The schema stores integer Unix seconds in MT5 server time without UTC normalization and has no explicit `available_time` or `event_time` field. The local controller shows the last-closed M5 bar and a pre-Observe write seam, but that file is untracked and absent from pinned OSV1 commit `9ced26cb3a7ae6aeefe6c1a2f63a493e28ceca48`; its invocation is not joined to the sealed corpus. Accordingly `bar_time + 300s` is only an M5 server-coordinate completion candidate, not a certified feature availability timestamp. Broker offset and historical DST remain unresolved.

## Development census

The null/sentinel census found 70,331 `\\N` cells, zero empty cells, zero NaN, zero Inf, zero numeric DBL_MAX/EMPTY_VALUE, zero literal `DBL_MAX`/`EMPTY_VALUE`, and 75,724,658 numeric zeros. Each requested typed token (`NULL`, `CENSORED`, `NOT_EVALUABLE`, `INSUFFICIENT_SUPPORT`, `OPEN`, `FROZEN_UNOPENED`) occurred zero times. Missing values remain distinct from numeric zero; no imputation was performed.

The ATR arithmetic check matched the source normalization within the serialization-rounding envelope for 152,755 US500 and 125,091 DE40 node rows (100% each for width and distance). This does not establish distributional transfer: dimensionless feature distributions differ, so the slice keeps instrument strata separate. Complete-case rank used 17 full-coverage dimensions without imputation: `r95=3` for US500 and `r95=1` for DE40. Structure lifecycle transitions were counted only within contiguous run/node chains (gap reset >300 seconds); cleared active denominators were ACTIVE 11,307 and NEW 4,588, with transition matrix `[[11307,0,2077],[4588,0,0],[0,0,0]]`, spectral gap 1.0, and three-step TV deviations 0.01899 (ACTIVE, n=10,505) / 0.14391 (NEW, n=681). Same-window Structure/Auction outputs are a coupled cluster, not independent evidence.

## Frozen a008 slice

The locked development candidate is US500 (four chronological windows: two train, one validation, one dev test) plus DE40 (three chronological transfer windows). It binds 70 TSVs totaling 1,082,388,711 bytes, 264,290 4 KiB payload chunks, and seven proposed Cold-H generations before wire overhead. No Phase 10.5, Phase 13, or Phase 13r holdout overlap was found. No model fitting occurred. The exact producer binding and invocation availability join remain required before features are used for fitting.

## Integrity and limits

The frozen a007 preflight verified 233/233 inherited file identities; the a007 source and artifact manifests verified 45/45 and 42/42 entries; the cbwa-v2 a007 source manifest still has its pinned SHA-256. The two deterministic receipt builds are byte-identical. The timing sidecar is `NOT_MEASURED`; this audit makes no performance claim. The manifest is sealed separately after every local artifact is static. Workbench registration is a post-manifest step.
"""
(D / "RESULTS.md").write_text(results, encoding="utf-8")
print(json.dumps({"receipt_sha256": receipt_sha, "deterministic": b1 == b2,
                  "timing_status": "NOT_MEASURED"}, sort_keys=True))
