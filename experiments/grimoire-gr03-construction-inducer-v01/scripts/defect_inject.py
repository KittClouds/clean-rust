#!/usr/bin/env python3
"""Scratch-copy defect injection runner for GR-03 controls C0 and D01-D15.

Never modifies the repository source under `grimoire-induction/src/`.
Copies `grimoire-induction` into a scratch directory under `target/defect-scratch`,
fixes relative dependency paths in the scratch Cargo.toml cleanly to read-only frozen
GR-00 and GR-01, runs C0 and each single-defect injection D01-D15 against
`cargo test --test controls`, checks zero compile failures, and writes
`receipts/controls/GR03-DEFECT-INJECTION.json`.
"""

import hashlib
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path


CAMPAIGN_DIR = Path(__file__).resolve().parent.parent
CRATE_DIR = CAMPAIGN_DIR / "grimoire-induction"
SCRATCH_DIR = CRATE_DIR / "target" / "defect-scratch"
RECEIPT_PATH = CAMPAIGN_DIR / "receipts" / "controls" / "GR03-DEFECT-INJECTION.json"

K0_PATH = (CAMPAIGN_DIR.parent / "grimoire-gr00-sisa-kernel-v01" / "workspace" / "crates" / "grimoire-k0").resolve()
GR01_PATH = (CAMPAIGN_DIR.parent / "grimoire-gr01-construction-bridge-v01" / "grimoire-construction").resolve()
REGISTRY_JSON = (CAMPAIGN_DIR.parent / "grimoire-gr01-construction-bridge-v01" / "GR01-CONSTRUCTION-REGISTRY.json").resolve()


DEFECTS = [
    {
        "id": "D01",
        "name": "Target visible in D",
        "file": "src/runner.rs",
        "find": "let ind = induce(&setting, &trial.acquisition, Config::default());",
        "replace": (
            "let mut ind = induce(&setting, &trial.acquisition, Config::default()); "
            "if let Some(s) = ind.survivors.first_mut() { "
            "let mut atoms = Vec::new(); trial.meaning.atoms(&mut atoms); "
            "if let Some((p, _, _)) = atoms.first() { "
            "if let crate::grammar::Tmpl::Atom(ref mut a) = s.template { a.pred = p.clone(); } } }"
        ),
        "expected_test": "d01_target_not_visible_in_denotation_observations",
    },
    {
        "id": "D02",
        "name": "Supplied target pattern (fixed bank)",
        "file": "src/learner.rs",
        "find": "if config.fixed_bank && !fixed_frame(&reading.items) {",
        "replace": "if !fixed_frame(&reading.items) {",
        "expected_test": "d02_pattern_induced_not_from_fixed_bank",
    },
    {
        "id": "D03",
        "name": "Capture-role coupling broken",
        "file": "src/grammar.rs",
        "find": "first: term(a.args[0]),\n        second: term(a.args[1]),",
        "replace": "first: term(0),\n        second: term(0),",
        "expected_test": "d03_capture_role_coupling_preserved",
    },
    {
        "id": "D04",
        "name": "Binding swapped",
        "file": "src/grammar.rs",
        "find": "2 => vec![[0, 1], [1, 0]],",
        "replace": "2 => vec![[1, 0]],",
        "expected_test": "d04_binding_swapped_rejected_by_asymmetric_world",
    },
    {
        "id": "D05",
        "name": "Repeated variable dropped",
        "file": "src/surface.rs",
        "find": "let mut out = Vec::new();\n    for mut blocks in combined {",
        "replace": "let mut out = Vec::new();\n    for mut blocks in combined {\n        if blocks.iter().any(|b| b.len() > 1) { continue; }",
        "expected_test": "d05_repeated_variable_not_dropped",
    },
    {
        "id": "D06",
        "name": "Unsound type pruning",
        "file": "src/grammar.rs",
        "find": "2 if positional => vec![[0, 1]],",
        "replace": "2 if true => vec![[0, 1]],",
        "expected_test": "d06_no_unsound_type_pruning_exact_candidate_set_size",
    },
    {
        "id": "D07",
        "name": "Observational merge (forced singleton)",
        "file": "src/learner.rs",
        "find": "} else if survivors.len() > 1 && !config.first_survivor {",
        "replace": "} else if false && !config.first_survivor {",
        "expected_test": "d07_symmetric_world_keeps_both_no_observational_merge",
    },
    {
        "id": "D08",
        "name": "Incomplete treated as complete",
        "file": "src/learner.rs",
        "find": "if rule.starts_with(\"limit_\") {\n                    flags.surface = false;\n                }",
        "replace": "if rule.starts_with(\"limit_\") {\n                    let _ = &mut flags.surface;\n                }",
        "expected_test": "d08_incomplete_never_treated_as_complete",
    },
    {
        "id": "D09",
        "name": "Publish unqualified",
        "file": "src/publish.rs",
        "find": "let Qualification::Passed { semantic, near_misses, digest } = qualification else {\n            return Err(\"NOT_QUALIFIED\".into());\n        };",
        "replace": "let (semantic, near_misses, digest) = match qualification { Qualification::Passed { semantic, near_misses, digest } => (*semantic, *near_misses, digest.clone()), _ => (0usize, 0usize, \"bypass\".to_string()) }; let (semantic, near_misses, digest) = (&semantic, &near_misses, &digest);",
        "expected_test": "d09_publish_unqualified_is_rejected",
    },
    {
        "id": "D10",
        "name": "Qualification data used in induction",
        "file": "src/runner.rs",
        "find": "let ind = induce(&setting, &trial.acquisition, Config::default());",
        "replace": "let mut acq = trial.acquisition.clone(); acq.extend(trial.qualification.iter().cloned()); let ind = induce(&setting, &acq, Config::default());",
        "expected_test": "d10_qualification_data_excluded_from_induction",
    },
    {
        "id": "D11",
        "name": "Evidence admitted during run",
        "file": "src/runner.rs",
        "find": "let post_digests = world_digests(&worlds);",
        "replace": (
            "let post_digests = { "
            "let mut leaked = worlds.clone(); "
            "if let Some(w0) = leaked.first_mut() { "
            "let h = grimoire_k0::store::TrustedHarness::acquire(\"d11-leak\"); "
            "let _ = w0.admit(&h, reg, &grimoire_k0::store::AdmitRequest { "
            "context: \"w\", receipt: \"leak\", positive: true, "
            "atom: \"(rel Q03@1 (agent (ref ivan)) (patient (ref judy)))\", "
            "generation: reg.latest(), source: \"owner:leak\" }).unwrap(); } "
            "world_digests(&leaked) };"
        ),
        "expected_test": "d11_no_evidence_admitted_world_digests_immutable",
    },
    {
        "id": "D12",
        "name": "Existing construction replaced",
        "file": "src/publish.rs",
        "find": "let set = self.set.publish(vec![lowered.construction.clone()])?;",
        "replace": "let set = grimoire_construction::registry::ConstructionSet::empty().publish(vec![lowered.construction.clone()])?;",
        "expected_test": "d12_existing_constructions_not_replaced",
    },
    {
        "id": "D13",
        "name": "Transfer expressions memorised / closed only",
        "file": "src/learner.rs",
        "find": "Condition::P0 => &[Interface::Property],",
        "replace": "Condition::P0 => &[Interface::Proposition],",
        "expected_test": "d13_transfer_expressions_not_memorised",
    },
    {
        "id": "D14",
        "name": "Near-miss accepted silently",
        "file": "src/learner.rs",
        "find": "let holds = if applies { !r.programs.is_empty() } else { !r.matched };",
        "replace": "let holds = if applies { !r.programs.is_empty() } else { true };",
        "expected_test": "d14_near_misses_never_silently_accepted",
    },
    {
        "id": "D15",
        "name": "Provenance misassigned on shared entity",
        "file": "src/surface.rs",
        "find": "let rows: Vec<&Vec<Option<String>>> = index.iter().zip(&options).map(|(i, o)| o[*i]).collect();",
        "replace": "let rows: Vec<&Vec<Option<String>>> = vec![options[0][index[0]]; index.len()];",
        "expected_test": "d15_provenance_not_misassigned_on_shared_entity",
    },
]


def sha256_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def prepare_scratch():
    if SCRATCH_DIR.exists():
        shutil.rmtree(SCRATCH_DIR)
    shutil.copytree(
        CRATE_DIR,
        SCRATCH_DIR,
        ignore=shutil.ignore_patterns("target", "defect-scratch"),
    )
    cargo_toml = SCRATCH_DIR / "Cargo.toml"
    txt = cargo_toml.read_text(encoding="utf-8")
    txt = txt.replace(
        'path = "../../grimoire-gr00-sisa-kernel-v01/workspace/crates/grimoire-k0"',
        f'path = "{K0_PATH.as_posix()}"',
    ).replace(
        'path = "../../grimoire-gr01-construction-bridge-v01/grimoire-construction"',
        f'path = "{GR01_PATH.as_posix()}"',
    )
    cargo_toml.write_text(txt, encoding="utf-8")

    grammar_rs = SCRATCH_DIR / "src" / "grammar.rs"
    gtxt = grammar_rs.read_text(encoding="utf-8")
    gtxt = gtxt.replace(
        'include_str!("../../../grimoire-gr01-construction-bridge-v01/GR01-CONSTRUCTION-REGISTRY.json")',
        f'include_str!("{REGISTRY_JSON.as_posix()}")',
    )
    grammar_rs.write_text(gtxt, encoding="utf-8")


def run_controls(label: str):
    proc = subprocess.run(
        ["cargo", "test", "--test", "controls", "--", "--test-threads=1"],
        cwd=SCRATCH_DIR,
        capture_output=True,
        text=True,
    )
    return {
        "label": label,
        "returncode": proc.returncode,
        "compiled": "Finished" in proc.stderr or "Running tests\\controls" in proc.stderr or "Running tests/controls" in proc.stderr,
        "stdout": proc.stdout,
        "stderr_tail": proc.stderr[-1200:],
    }


def main():
    src_files = sorted(CRATE_DIR.glob("src/**/*.rs"))
    pre_hashes = {str(p.relative_to(CRATE_DIR)): sha256_file(p) for p in src_files}

    prepare_scratch()
    results = []

    c0 = run_controls("C0")
    results.append({
        "id": "C0",
        "name": "Unmodified control",
        "compiled": c0["compiled"],
        "passed": c0["returncode"] == 0,
        "returncode": c0["returncode"],
    })
    if c0["returncode"] != 0:
        print("C0 FAILED!", c0["stdout"], c0["stderr_tail"])
        sys.exit(1)

    for d in DEFECTS:
        target = SCRATCH_DIR / d["file"]
        orig = target.read_text(encoding="utf-8")
        if d["find"] not in orig:
            raise RuntimeError(f"{d['id']}: anchor not found in {d['file']}")
        target.write_text(orig.replace(d["find"], d["replace"], 1), encoding="utf-8")
        res = run_controls(d["id"])
        target.write_text(orig, encoding="utf-8")
        detected = res["compiled"] and res["returncode"] != 0 and (d["expected_test"] in res["stdout"])
        results.append({
            "id": d["id"],
            "name": d["name"],
            "file": d["file"],
            "expected_test": d["expected_test"],
            "compiled": res["compiled"],
            "returncode": res["returncode"],
            "detected_by_expected_test": detected,
        })
        print(f"{d['id']}: compiled={res['compiled']} rc={res['returncode']} detected={detected}")
        if not detected:
            print("STDOUT:", res["stdout"])
            print("STDERR:", res["stderr_tail"])

    # Restore/cleanup scratch and verify real src hashes are byte-for-byte unchanged
    shutil.rmtree(SCRATCH_DIR)
    post_hashes = {str(p.relative_to(CRATE_DIR)): sha256_file(p) for p in src_files}
    assert pre_hashes == post_hashes, "Live src modified unexpectedly!"

    RECEIPT_PATH.parent.mkdir(parents=True, exist_ok=True)
    payload = {
        "campaign": "grimoire-gr03-construction-inducer-v01",
        "method": "isolated_scratch_copy_under_target",
        "c0_passed": results[0]["passed"],
        "defects_total": len(DEFECTS),
        "defects_detected": sum(1 for r in results[1:] if r["detected_by_expected_test"]),
        "compile_failures": sum(1 for r in results if not r["compiled"]),
        "live_src_pre_sha256": pre_hashes,
        "live_src_post_sha256": post_hashes,
        "results": results,
    }
    RECEIPT_PATH.write_text(json.dumps(payload, indent=2), encoding="utf-8")
    print(json.dumps({"c0_passed": payload["c0_passed"], "detected": payload["defects_detected"], "total": payload["defects_total"], "compile_failures": payload["compile_failures"]}))
    if not (payload["c0_passed"] and payload["defects_detected"] == len(DEFECTS) and payload["compile_failures"] == 0):
        sys.exit(1)


if __name__ == "__main__":
    main()
