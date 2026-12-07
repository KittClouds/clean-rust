#!/usr/bin/env python3
"""Defect-injection harness for GR-00 SISA-K0 v02 (contract section 26; Python standard library only).

Each defect class D01 to D12 is one textual mutation of one source file, applied to a copy of the
workspace in scratch space. The qualified source tree is never modified. Every mutation must match
its anchor exactly once, or the run stops. A clean control copy runs first. A defect counts as
detected only if it compiles and at least one prospectively specified contract test fails.

Usage: python -I defect_inject_v02.py <workspace-dir> <scratch-dir> <receipt-json>
"""

import hashlib
import json
import os
import re
import shutil
import subprocess
import sys

DEFECTS = [
    ("D01", "Swap semantic roles.", "src/validate.rs",
     "        out.sort_by(|a, b| a.0.as_bytes().cmp(b.0.as_bytes()));",
     "        if out.len() >= 2 { let first = out[0].1.clone(); out[0].1 = out[1].1.clone(); out[1].1 = first; }\n"
     "        out.sort_by(|a, b| a.0.as_bytes().cmp(b.0.as_bytes()));"),
    ("D02", "Treat UNKNOWN as REFUTED.", "src/eval.rs",
     "Some(s) => s.status(key, self.at),",
     "Some(s) => { let r = s.status(key, self.at); if r == Status::UNKNOWN { Status::REFUTED } else { r } },"),
    ("D03", "Collapse BOTH to SUPPORTED.", "src/eval.rs",
     "Some(s) => s.status(key, self.at),",
     "Some(s) => { let r = s.status(key, self.at); if r == Status::BOTH { Status::SUPPORTED } else { r } },"),
    ("D04", "Implement negation incorrectly.", "src/eval.rs",
     "Prop::Not(q) => Ok(self.eval(q, env, m)?.not()),",
     "Prop::Not(q) => Ok(self.eval(q, env, m)?),"),
    ("D05", "Export evidence across contexts.", "src/store.rs",
     "pub fn context(&self, ctx: &str) -> Option<&ContextState> {\n        self.contexts.get(ctx)",
     "pub fn context(&self, ctx: &str) -> Option<&ContextState> {\n        self.contexts.get(ctx).or_else(|| self.contexts.values().next())"),
    ("D06", "Ignore predicate type violations.", "src/validate.rs",
     "if t.ty() != declared.ty {",
     "if false && t.ty() != declared.ty {"),
    ("D07", "Permit an unbound variable.", "src/validate.rs",
     "None => Err(Error::new(Class::ScopeViolation, \"UNBOUND_VARIABLE\")),",
     "None => Ok(Term::Ref(\"e0\".to_string())),"),
    ("D08", "Treat incomplete domains as complete.", "src/eval.rs",
     "if dom.complete {",
     "if true {"),
    ("D09", "Convert ASSERT directly into admitted evidence.", "src/store.rs",
     "        let id = format!(\"A{}\", state.assertions.len() + 1);",
     "        let id = format!(\"A{}\", state.assertions.len() + 1);\n"
     "        state.admitted.push(AdmittedRecord { sequence: state.evidence_generation + 1, key: cp.canonical().to_string(), positive: true, receipt: id.clone(), source: String::from(\"assert\"), generation: cp.generation() });\n"
     "        state.evidence_generation += 1;"),
    ("D10", "Treat budget exhaustion as completed UNKNOWN.", "src/eval.rs",
     "Err(Exhausted) => Completion::Incomplete(Cause::BudgetExhausted),",
     "Err(Exhausted) => Completion::Complete(Status::UNKNOWN),"),
    ("D11", "Accept a registry-generation mismatch.", "src/registry.rs",
     ".get(generation as usize)",
     ".get(generation as usize).or_else(|| self.history.last())"),
    ("D12", "Collapse distinct semantic expressions during canonicalization.", "src/canon.rs",
     "Prop::Exists { domain, body } => format!(\"(exists {} {})\", domain, encode(body)),",
     "Prop::Exists { domain, body } => format!(\"(exists {})\", encode(body)),"),
]

TEST_LINE = re.compile(r"^test (\S+) \.\.\. (ok|FAILED)$", re.MULTILINE)


def sha256_bytes(data):
    return hashlib.sha256(data).hexdigest()


def fresh_copy(src, dst):
    if os.path.exists(dst):
        shutil.rmtree(dst)
    shutil.copytree(src, dst, ignore=shutil.ignore_patterns("target"))


def apply_mutation(root, rel, old, new):
    path = os.path.join(root, "crates", "grimoire-k0", *rel.split("/"))
    with open(path, "rb") as fh:
        data = fh.read()
    text = data.decode("utf-8")
    count = text.count(old)
    if count != 1:
        raise SystemExit("anchor for %s matched %d times in %s" % (rel, count, path))
    mutated = text.replace(old, new).encode("utf-8")
    with open(path, "wb") as fh:
        fh.write(mutated)
    return sha256_bytes(mutated), path


def run_suite(root, target_dir):
    env = dict(os.environ)
    env["CARGO_TARGET_DIR"] = target_dir
    proc = subprocess.run(
        ["cargo", "test", "-p", "grimoire-k0", "--offline", "--no-fail-fast"],
        cwd=root, env=env, capture_output=True, text=True,
    )
    out = proc.stdout + proc.stderr
    compiled = "could not compile" not in out and "error[E" not in out
    results = TEST_LINE.findall(out)
    failed = sorted(name for name, status in results if status == "FAILED")
    passed = sum(1 for _, status in results if status == "ok")
    return {
        "compile_ok": compiled,
        "passed": passed,
        "failed": len(failed),
        "failing_tests": failed,
    }


def main(argv):
    if len(argv) != 4:
        sys.stderr.write("usage: defect_inject_v02.py <workspace-dir> <scratch-dir> <receipt-json>\n")
        return 2
    workspace, scratch, receipt_path = argv[1:]
    os.makedirs(scratch, exist_ok=True)

    entries = []
    control_root = os.path.join(scratch, "control")
    fresh_copy(workspace, control_root)
    control = run_suite(control_root, os.path.join(scratch, "target-control"))
    entries.append({
        "defect": "CONTROL",
        "description": "unmutated copy; every contract test must pass",
        "file": None,
        "mutation_sha256": None,
        "compile_ok": control["compile_ok"],
        "passed": control["passed"],
        "failed": control["failed"],
        "failing_tests": control["failing_tests"],
        "verdict": "CONTROL_PASS" if control["compile_ok"] and control["failed"] == 0 else "CONTROL_FAIL",
    })

    for code, description, rel, old, new in DEFECTS:
        root = os.path.join(scratch, code.lower())
        fresh_copy(workspace, root)
        mut_sha, path = apply_mutation(root, rel, old, new)
        result = run_suite(root, os.path.join(scratch, "target-" + code.lower()))
        detected = result["compile_ok"] and result["failed"] > 0
        entries.append({
            "defect": code,
            "description": description,
            "file": "crates/grimoire-k0/" + rel,
            "mutation_sha256": mut_sha,
            "compile_ok": result["compile_ok"],
            "passed": result["passed"],
            "failed": result["failed"],
            "failing_tests": result["failing_tests"],
            "verdict": "DETECTED" if detected else "NOT_DETECTED",
        })

    detected_count = sum(1 for e in entries if e["verdict"] == "DETECTED")
    receipt = {
        "schema": "grimoire.gr00.v02.defect-injection-receipt.v01",
        "control_verdict": entries[0]["verdict"],
        "defect_classes": len(DEFECTS),
        "detected": detected_count,
        "all_detected": detected_count == len(DEFECTS) and entries[0]["verdict"] == "CONTROL_PASS",
        "entries": entries,
    }
    with open(receipt_path, "w", encoding="utf-8", newline="\n") as fh:
        json.dump(receipt, fh, indent=2)
        fh.write("\n")
    for e in entries:
        print("%-8s %-14s failed=%-3s %s" % (e["defect"], e["verdict"], e["failed"], ",".join(e["failing_tests"][:3])))
    print("detected %d of %d; control=%s" % (detected_count, len(DEFECTS), entries[0]["verdict"]))
    return 0 if receipt["all_detected"] else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
