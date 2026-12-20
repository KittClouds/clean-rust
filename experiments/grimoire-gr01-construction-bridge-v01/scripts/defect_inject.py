"""Defect injection D01 to D10 on scratch copies. The source tree is never modified.

A defect is detected only if the mutated copy compiles and a development test fails.
The unmodified control must pass.

usage: python -I defect_inject.py SCRATCH_DIR OUT_JSON
"""
import json
import os
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
K0 = os.path.join(os.path.dirname(HERE), "grimoire-gr00-sisa-kernel-v01",
                  "workspace", "crates", "grimoire-k0").replace(os.sep, "/")
BANK = "GR01-CONSTRUCTION-REGISTRY.json"


def text_edit(file, old, new):
    def apply(root):
        p = os.path.join(root, "grimoire-construction", "src", file)
        s = open(p, encoding="utf-8").read()
        assert s.count(old) == 1, (file, old, s.count(old))
        open(p, "w", encoding="utf-8", newline="\n").write(s.replace(old, new))
    return apply


def bank_edit(cid, change):
    def apply(root):
        p = os.path.join(root, BANK)
        bank = json.load(open(p, encoding="utf-8"))
        (c,) = [c for c in bank if c["construction_id"] == cid]
        c["template"] = change(c["template"])
        json.dump(bank, open(p, "w", encoding="utf-8", newline="\n"))
    return apply


def swap_roles(t):
    rel = t["property"]["body"]["give"]["body"]["rel"]
    rel["first"], rel["second"] = rel["second"], rel["first"]
    return t


def drop_not(t):
    t["property"]["body"] = t["property"]["body"]["not"]
    return t


def reverse_scope(t):
    q = t["prop"]["quant"]
    give = q["body"]["give"]
    q["body"], give["body"] = give["body"], {"quant": q}
    return {"prop": {"give": give}}


DEFECTS = [
    ("D01", "swap participant roles", bank_edit("vp.active", swap_roles)),
    ("D02", "ignore role types", text_edit(
        "transduce.rs", "if r.ty != actual {", "if r.ty != actual && out.len() > 99 {")),
    ("D03", "drop negation", bank_edit("vp.neg", drop_not)),
    ("D04", "reverse quantifier order", bank_edit("s.wide-exists", reverse_scope)),
    ("D05", "lose binder scope", text_edit("semantic.rs", "self.next += 1;\n        self.names", "self.names")),
    ("D06", "keep only the first interpretation", text_edit(
        "transduce.rs", ".take(s.limits.finals)", ".take(1)")),
    ("D07", "skip unrecognised words and emit the known predicate", text_edit(
        "transduce.rs", "if o.from != at || o.to > end || o.category.is_some() {",
        "if o.from < at || o.to > end || o.category.is_some() {")),
    ("D08", "ignore an exhausted search limit", text_edit(
        "transduce.rs", "let outcome = if s.limit.is_some() {", "let outcome = if s.limit.is_some() && n == 0 {")),
    ("D09", "record evidence from a proposal", text_edit(
        "transduce.rs", "    envelope.check()?;\n    if environment",
        "    envelope.check()?;\n    let _ledger = grimoire_k0::store::Store::default();\n    if environment")),
    ("D10", "misassociate occurrence provenance", text_edit(
        "transduce.rs", "occurrence: o.id.clone(),", "occurrence: self.occurrences[0].id.clone(),")),
]


def run(root, target):
    env = dict(os.environ, CARGO_TARGET_DIR=target)
    crate = os.path.join(root, "grimoire-construction")
    build = subprocess.run(["cargo", "test", "--release", "--no-run"], cwd=crate, env=env,
                           capture_output=True, text=True, errors="replace")
    if build.returncode:
        return False, [], build.stderr[-2000:]
    test = subprocess.run(["cargo", "test", "--release", "--test", "bridge"], cwd=crate, env=env,
                          capture_output=True, text=True, errors="replace")
    failed = [ln.split()[1] for ln in test.stdout.splitlines()
              if ln.startswith("test ") and ln.endswith("FAILED")]
    return True, failed, ""


def main(scratch, out):
    results = []
    for ident, what, apply in [("CONTROL", "unmodified", None)] + DEFECTS:
        root = os.path.join(scratch, ident)
        shutil.rmtree(root, ignore_errors=True)
        shutil.copytree(os.path.join(HERE, "grimoire-construction"),
                        os.path.join(root, "grimoire-construction"))
        shutil.copy(os.path.join(HERE, BANK), root)
        manifest = os.path.join(root, "grimoire-construction", "Cargo.toml")
        s = open(manifest, encoding="utf-8").read()
        s = s.replace("../../grimoire-gr00-sisa-kernel-v01/workspace/crates/grimoire-k0", K0)
        open(manifest, "w", encoding="utf-8", newline="\n").write(s)
        if apply:
            apply(root)
        # One build directory per copy: a shared one reused stale binaries (attempt 1).
        compiled, failed, log = run(root, os.path.join(root, "target"))
        detected = compiled and bool(failed)
        ok = compiled and not failed if ident == "CONTROL" else detected
        results.append({"id": ident, "defect": what, "compiled": compiled,
                        "failed_tests": failed, "ok": ok, "build_log": log})
        print(ident, "ok" if ok else "NOT OK", failed, log[-600:])
    json.dump({"results": results}, open(out, "w", newline="\n"), indent=1)
    sys.exit(0 if all(r["ok"] for r in results) else 1)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
