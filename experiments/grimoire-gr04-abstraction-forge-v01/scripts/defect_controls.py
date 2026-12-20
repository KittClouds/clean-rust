"""Apply each declared defect to a scratch copy of the workspace and require a test to fail.

No defect switch exists in the source tree. Usage: python -I defect_controls.py <scratch-dir>
"""
import json
import pathlib
import shutil
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
WORKSPACE = ROOT / "workspace"
KERNEL = (ROOT.parent / "grimoire-gr00-sisa-kernel-v01/workspace/crates/grimoire-k0").as_posix()
RELATIVE = "../../../../grimoire-gr00-sisa-kernel-v01/workspace/crates/grimoire-k0"

L = "crates/grimoire-abstraction/src/"
H = "crates/grimoire-gr04-harness/src/lib.rs"
ENGINE = ("grimoire-abstraction", "engine")
CONF = ("grimoire-gr04-harness", "conformance")

DEFECTS = [
    ("01 no index shift under binders", L + "def.rs",
     "T::Var(j, ty) => T::Var(j + depth, *ty),", "T::Var(j, ty) => T::Var(*j, *ty),",
     ENGINE, "outer_variable_argument_is_shifted_under_binders"),
    ("02 degenerate instance admitted", L + "def.rs",
     "        if lost {\n            return Err(Reject::Degenerate);", "        if false && lost {\n            return Err(Reject::Degenerate);",
     ENGINE, "internal_degeneracy_is_rejected"),
    ("03 alignment by canonical order only", L + "antiunify.rs",
     "for j in 0..y.len() {", "for j in at..at + 1 {",
     ENGINE, "alignment_searches_every_bijection"),
    ("04 identical columns not shared", L + "antiunify.rs",
     "columns.iter().position(|c| *c == key).unwrap_or_else", "None::<usize>.unwrap_or_else",
     ENGINE, "identical_columns_share_a_parameter"),
    ("05 constant silently lifted", L + "antiunify.rs",
     "if s == t && matches!(s, T::Ref(_) | T::Lit(_)) {", "if false {",
     ENGINE, "constants_that_never_vary_are_retained"),
    ("06 size checked after expansion", L + "def.rs",
     "        let mut b = self.bounds(id, snap, ctx)?;\n",
     "        {\n            let d = self.get(id).ok_or(Reject::UnknownDependency)?;\n"
     "            let args: Vec<T> = d.params.iter().map(|_| T::Ref(\"a\".into())).collect();\n"
     "            validate_closed(&self.instantiate(id, &args)?.source(), snap, ctx)\n"
     "                .map_err(|e| Reject::Kernel(e.to_string()))?;\n        }\n"
     "        let mut b = self.bounds(id, snap, ctx)?;\n",
     ENGINE, "hierarchy_is_accounted_before_building"),
    ("07 definition redefined under one id", L + "def.rs",
     "if rebuilt.id != def.id || rebuilt.body != def.body || rebuilt.params != def.params {",
     "if false && (rebuilt.id != def.id || rebuilt.body != def.body || rebuilt.params != def.params) {",
     ENGINE, "dependencies_are_validated_and_identities_are_immutable"),
    ("08 disjoint cover reported as optimal", L + "rewrite.rs",
     "if to != mask && v < f[to][k + 1] {", "if mask & m == 0 && v < f[to][k + 1] {",
     ENGINE, "overlapping_cover_beats_inline_and_disjoint"),
    ("09 greedy reported as optimum", L + "select.rs",
     "if s < best.0 {", "if false && s < best.0 {",
     CONF, "greedy_is_not_reported_as_the_optimum"),
    ("10 hidden program visible to recruitment", H,
     "    let atoms = ground_atoms(&universe);\n",
     "    universe.preds.retain(|p| spec.hidden.encode().contains(&p.0));\n    let atoms = ground_atoms(&universe);\n",
     CONF, "the_view_does_not_depend_on_the_hidden_program"),
    ("11 task entities present in history", H,
     "[\"m\", \"n\", \"o\"].iter().map(|s| format!(\"t{n}{s}\")).collect()",
     "{ let _ = n; [\"a\", \"b\", \"c\"].iter().map(|s| s.to_string()).collect() }",
     CONF, "task_entities_are_absent_from_history"),
    ("12 ambiguous task reported solved", L + "search.rs",
     "report.outcome = if reps.len() == 1 {", "report.outcome = if reps.len() >= 1 {",
     CONF, "constructed_mimics_are_not_reported_solved"),
]


def copy_workspace(dest):
    if dest.exists():
        shutil.rmtree(dest)
    # Fresh modification times, so cargo cannot reuse an object built from a previous defect.
    shutil.copytree(WORKSPACE, dest, ignore=shutil.ignore_patterns("target"), copy_function=shutil.copyfile)
    for manifest in dest.glob("crates/*/Cargo.toml"):
        text = manifest.read_text(encoding="utf-8").replace(RELATIVE, KERNEL)
        manifest.write_text(text, encoding="utf-8", newline="\n")


def run(dest, target, package, test, name):
    proc = subprocess.run(
        ["cargo", "test", "--offline", "--release", "-p", package, "--test", test, "--", name],
        cwd=dest, capture_output=True, text=True, timeout=900,
        env={**__import__("os").environ, "CARGO_TARGET_DIR": str(target)},
    )
    return proc.returncode, proc.stdout + proc.stderr


def main():
    scratch = pathlib.Path(sys.argv[1]).resolve()
    target = scratch / "target"
    copy = scratch / "copy"
    results = []
    for label, rel, old, new, (package, test), name in DEFECTS:
        copy_workspace(copy)
        code, out = run(copy, target, package, test, name)
        clean = code == 0 and "1 passed" in out
        path = copy / rel
        source = path.read_text(encoding="utf-8")
        anchors = source.count(old)
        if anchors == 1:
            path.write_text(source.replace(old, new), encoding="utf-8", newline="\n")
            code, out = run(copy, target, package, test, name)
        detected = anchors == 1 and code != 0 and "test result: FAILED" in out
        results.append({"defect": label, "file": rel, "anchor_count": anchors,
                        "test": name, "passes_without_defect": clean, "detected": detected})
        print(f"{label}: anchor={anchors} clean_pass={clean} detected={detected}", flush=True)
        if not detected:
            print(out[-3000:])
    summary = {"defects": len(results),
               "detected": sum(r["detected"] for r in results),
               "clean_passes": sum(r["passes_without_defect"] for r in results),
               "results": results}
    (ROOT / "receipts/defect-controls.json").write_text(
        json.dumps(summary, indent=1) + "\n", encoding="utf-8", newline="\n")
    print(f"detected {summary['detected']}/{summary['defects']}")


if __name__ == "__main__":
    main()
