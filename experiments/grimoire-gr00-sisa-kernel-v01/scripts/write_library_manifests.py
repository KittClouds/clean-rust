#!/usr/bin/env python3
"""Writes the v02 Library attempt manifests (metadata-only, proposed research). Standard library only.

Attempts keep stable identities. Failed attempts are kept alongside the successful one; none replaces another.
"""
import json
import os
import sys

ROOT = os.path.abspath(sys.argv[1])
OUT = os.path.join(ROOT, "manifests", "library")
CAMPAIGN = "grimoire-gr00-sisa-kernel-v01"


def p(rel):
    return os.path.join(ROOT, rel.replace("/", os.sep))


def art(rel, cls, media, label):
    return {"path": p(rel), "artifact_class": cls, "media_type": media, "label": label}


manifests = {
    "LIBRARY-MANIFEST-V02-GATE-E-A001-SUCCEEDED.json": {
        "campaign": CAMPAIGN,
        "run_slug": "gr00-sisa-k0-v02-development-gate-a001",
        "title": "GR-00 SISA-K0 v02 development gate E, attempt 2 (SUCCEEDED, development scope)",
        "summary": "Attempt 2 of the development gate. Attempt 1 was submitted with an invalid artifact class; the call failed after three of ten artifacts were linked, and that partial record is retained unchanged as attempt 1 (its title says SUCCEEDED, but it is incomplete). Attempt 2 is the complete registration and is linked to attempt 1 as its retry. Development-scope gate for the v02 K0 subset: fmt, clippy -D warnings, 70 contract tests, deterministic replay of the Rust runner on the 60-fixture development population, byte-equal differential against the independent Python reference (181 metamorphic pairs, 0 failed), defect injection D01 to D12 with a passing control, source and fixture manifests, dependency manifest and exposure ledger. Development population only; not sealed; not terminal. Terminal gates remain open (disposition GR00_SISA_K0_HOLD). Metadata only. Review ai_only.",
        "status": "succeeded",
        "provenance": {"produced_by": {"label": "claude_code", "basis": "manifest_declared"}, "retention": "metadata_only"},
        "review": {"kind": "ai_only", "reviewers": []},
        "tags": ["grimoire", "gr-00", "sisa-k0", "v02", "development", "gate-e", "exploratory"],
        "artifacts": [
            art("receipts/GR00-V02-GATE-E-CHECKS.json", "receipt", "application/json", "GR-00 v02 gate E checks (all pass)"),
            art("receipts/DEV-DIFFERENTIAL-RECEIPT-V02.json", "receipt", "application/json", "GR-00 v02 differential receipt: byte-equal, 181 metamorphic pairs, 0 failed"),
            art("receipts/DEFECT-INJECTION-RECEIPT-V02.json", "receipt", "application/json", "GR-00 v02 defect injection receipt: control pass, 12 of 12 detected"),
            art("manifests/GR00-V02-SOURCE-MANIFEST.json", "artifact", "application/json", "GR-00 v02 source manifest"),
            art("manifests/GR00-V02-SOURCE-MANIFEST-VERIFY.json", "receipt", "application/json", "GR-00 v02 source manifest recomputation (pass)"),
            art("manifests/GR00-V02-FIXTURE-MANIFEST.json", "artifact", "application/json", "GR-00 v02 development fixture manifest"),
            art("manifests/GR00-DEPENDENCY-MANIFEST-V01.json", "artifact", "application/json", "GR-00 v02 dependency manifest (sha2 0.10 closure)"),
            art("manifests/GR00-EXPOSURE-LEDGER-V01.json", "receipt", "application/json", "GR-00 v02 exposure ledger"),
            art("GR00-K0-COMPLETENESS-MATRIX-V01.json", "receipt", "application/json", "GR-00 completeness matrix with v02 status fields"),
            art("GR00-TERMINAL-READINESS-V02.md", "summary", "text/markdown", "GR-00 v02 terminal readiness reconciliation (HOLD)"),
        ],
    },
    "LIBRARY-MANIFEST-V02-DEFECT-A001-FAILED.json": {
        "campaign": CAMPAIGN,
        "run_slug": "gr00-sisa-k0-v02-defect-injection-a001",
        "title": "GR-00 SISA-K0 v02 defect injection attempt 1 (FAILED: control failed on a shared target directory)",
        "summary": "First defect-injection run. Control verdict CONTROL_FAIL: copies at identical paths reused stale build artifacts from one shared CARGO_TARGET_DIR. Cause fixed by giving each copy its own target directory. Failure kept as evidence; no artifact bytes retained because the receipt was overwritten by later runs. Metadata only. Review ai_only.",
        "status": "failed",
        "provenance": {"produced_by": {"label": "claude_code", "basis": "manifest_declared"}, "retention": "metadata_only"},
        "review": {"kind": "ai_only", "reviewers": []},
        "tags": ["grimoire", "gr-00", "sisa-k0", "v02", "defect-injection", "failed-attempt", "exploratory"],
        "artifacts": [],
    },
    "LIBRARY-MANIFEST-V02-DEFECT-A002-FAILED.json": {
        "campaign": CAMPAIGN,
        "run_slug": "gr00-sisa-k0-v02-defect-injection-a002",
        "title": "GR-00 SISA-K0 v02 defect injection attempt 2 (FAILED: D04 not detected)",
        "summary": "Second defect-injection run with a clean control. D04 (incorrect negation) was NOT_DETECTED: no test exercised NOT on a non-fixed status, because UNKNOWN and BOTH are fixed points of NOT. This was a suite gap, not a kernel defect. Added negation_swaps_supported_and_refuted_in_evaluation; attempt 3 re-ran on the strengthened suite. Failure kept as evidence; receipt bytes overwritten by later runs. Metadata only. Review ai_only.",
        "status": "failed",
        "provenance": {"produced_by": {"label": "claude_code", "basis": "manifest_declared"}, "retention": "metadata_only"},
        "review": {"kind": "ai_only", "reviewers": []},
        "tags": ["grimoire", "gr-00", "sisa-k0", "v02", "defect-injection", "failed-attempt", "exploratory"],
        "artifacts": [],
    },
}

os.makedirs(OUT, exist_ok=True)
for name, body in manifests.items():
    with open(os.path.join(OUT, name), "w", encoding="utf-8", newline="\n") as fh:
        json.dump(body, fh, indent=2)
        fh.write("\n")
    print("wrote", name)
