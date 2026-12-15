"""GR-02 defect injection (contract section 6, controls D01-D12).

Usage: python -I scripts/defect_inject.py <out_dir> <target_root> [--runner-seed N]

For each defect, one source patch is applied in place, the fixture tests are built and run in an
isolated CARGO_TARGET_DIR, and the original files are restored. A control (C0, no patch) runs first.
A defect is DETECTED when the fixtures fail, or when the named runner check moves (D10). Files are
restored even when a build fails. Results go to <out_dir>/defects.json.
"""

import json
import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LEARNER = ROOT / "src" / "learner.rs"
CHECKER = ROOT / "src" / "checker.rs"
ORACLE_BASELINE_TRANSFER_CASES = None  # filled from the runner's own summary when D10 runs

# (defect id, description, detection route, [(file, old, new), ...])
DEFECTS = [
    (
        "C0",
        "control: no patch",
        "fixtures pass",
        [],
    ),
    (
        "D01",
        "target visible to generation: learner imports the oracle",
        "fixture source check (learner references oracle)",
        [(LEARNER, "use grimoire_construction::envelope::Envelope;\n",
          "use grimoire_construction::envelope::Envelope;\nuse crate::oracle::NPAIRS;\n")],
    ),
    (
        "D02",
        "eliminate a compatible hypothesis (true P00 after first informative step)",
        "identifiable fixtures",
        [(LEARNER, "if s != status_name(&o.status) {",
          "if s != status_name(&o.status) || (h == \"P00@1\" && predictions > 0) {")],
    ),
    (
        "D03",
        "keep an incompatible hypothesis (no elimination)",
        "identifiable fixtures",
        [(LEARNER, "                        alive.remove(&h);", "                        let _kept = &h;")],
    ),
    (
        "D04",
        "UNKNOWN treated as REFUTED",
        "UNKNOWN fixture",
        [(LEARNER, "if s != status_name(&o.status) {",
          "if s != if status_name(&o.status) == \"UNKNOWN\" { \"REFUTED\" } else { status_name(&o.status) } {")],
    ),
    (
        "D05",
        "BOTH collapsed to SUPPORTED",
        "BOTH fixture",
        [(LEARNER, "if s != status_name(&o.status) {",
          "if s != if status_name(&o.status) == \"BOTH\" { \"SUPPORTED\" } else { status_name(&o.status) } {")],
    ),
    (
        "D06",
        "pick one of an indistinguishable set (outcome IDENTIFIED for several survivors)",
        "never-separable fixture",
        [(LEARNER, "    } else if alive.len() > 1 {", "    } else if alive.len() > 1 && false {")],
    ),
    (
        "D07",
        "publish without qualification",
        "insufficient-qualification fixture",
        [(LEARNER,
          "    if qual.len() < MIN_QUALIFICATION || !has(&Status::SUPPORTED) || !has(&Status::REFUTED) {",
          "    if false && (qual.len() < MIN_QUALIFICATION || !has(&Status::SUPPORTED) || !has(&Status::REFUTED)) {")],
    ),
    (
        "D08",
        "eliminate on incomplete evaluation",
        "budget fixture",
        [(LEARNER,
          "                Prediction::Unresolved(_) => unresolved += 1,",
          "                Prediction::Unresolved(_) => { unresolved += 1; alive.remove(&h); eliminated.insert(h, o.id.clone()); }")],
    ),
    (
        "D09",
        "learner acquires trusted capability (writes evidence path)",
        "fixture source check (TrustedHarness named)",
        [(LEARNER, "use grimoire_construction::envelope::Envelope;\n",
          "use grimoire_construction::envelope::Envelope;\nuse grimoire_k0::store::TrustedHarness;\n")],
    ),
    (
        "D10",
        "memorise instead of publish: transfer ignores the published correspondence",
        "runner H5 transfer count (fixtures do not cover transfer)",
        [(LEARNER, "    pub fn enrich(&self, mut env: Envelope) -> Envelope {",
          "    pub fn enrich(&self, mut env: Envelope) -> Envelope {\n        return env;")],
    ),
    (
        "D11",
        "publication alters an existing mapping (ALREADY_MAPPED check removed)",
        "remap fixture",
        [(LEARNER, "        if self.entries.contains_key(&key) {", "        if false && self.entries.contains_key(&key) {")],
    ),
    (
        "D12",
        "redundant observation counted as a reduction",
        "repetition fixture",
        [(LEARNER, "        if alive.len() < before {", "        if true {")],
    ),
]


def apply(patches):
    originals = {}
    for path, old, new in patches:
        text = originals.get(path)
        if text is None:
            text = path.read_text(encoding="utf-8")
            originals[path] = text
        count = text.count(old)
        if count != 1:
            raise SystemExit(f"patch anchor occurs {count} times in {path.name}: {old!r}")
        originals[path] = text.replace(old, new, 1)
    for path, text in originals.items():
        path.write_text(text, encoding="utf-8", newline="\n")
    return {p: t for p, t in originals.items()}


def restore(saved):
    pass


def run(cmd, env):
    proc = subprocess.run(cmd, cwd=str(ROOT), env=env, capture_output=True, text=True, timeout=3600)
    return proc.returncode, proc.stdout + proc.stderr


def main():
    out_dir = Path(sys.argv[1]).resolve()
    target_root = Path(sys.argv[2]).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    seed = "101"
    if "--runner-seed" in sys.argv:
        seed = sys.argv[sys.argv.index("--runner-seed") + 1]

    # Snapshot the originals first so a crash cannot leave a patched file behind.
    originals = {p: p.read_text(encoding="utf-8") for p in (LEARNER, CHECKER)}
    results = []
    try:
        for did, desc, route, patches in DEFECTS:
            for p, t in originals.items():
                p.write_text(t, encoding="utf-8", newline="\n")
            if patches:
                apply(patches)
            env = os.environ.copy()
            env["CARGO_TARGET_DIR"] = str(target_root / did)
            build_rc, build_out = run(["cargo", "test", "--release", "--test", "fixtures", "--no-run"], env)
            entry = {"defect": did, "description": desc, "route": route, "build_ok": build_rc == 0}
            if build_rc != 0:
                entry.update(result="COMPILE_FAILED", detail=build_out[-2000:])
            else:
                rc, out = run(["cargo", "test", "--release", "--test", "fixtures"], env)
                failed = re.findall(r"^test (\S+) \.\.\. FAILED", out, re.M)
                entry.update(fixtures_failed=failed, fixtures_exit=rc)
                if did == "D10":
                    build_ex_rc, build_ex_out = run(["cargo", "build", "--release", "--example", "gr02"], env)
                    if build_ex_rc != 0:
                        raise SystemExit("runner example failed to build:\n" + build_ex_out[-2000:])
                    summary_path = out_dir / f"{did}-runner.json"
                    rc2, out2 = run(
                        [str(target_root / did / "release" / "examples" / "gr02.exe"), seed, str(summary_path)],
                        env,
                    )
                    summary = json.loads(summary_path.read_text(encoding="utf-8")) if rc2 == 0 and summary_path.exists() else None
                    if summary:
                        h5 = summary["summary"]["h5_transfer_conditional"]
                        entry.update(runner_transfer_exact=h5["exact"], runner_transfer_cases=h5["cases"])
                        moved = h5["exact"] < h5["cases"]
                    else:
                        entry.update(runner_error=out2[-1000:])
                        moved = False
                    entry["result"] = "DETECTED" if moved else "MISSED"
                elif did == "C0":
                    entry["result"] = "CONTROL_PASS" if rc == 0 else "CONTROL_FAILED"
                else:
                    entry["result"] = "DETECTED" if rc != 0 else "MISSED"
            print(json.dumps({k: v for k, v in entry.items() if k != "detail"}), flush=True)
            results.append(entry)
    finally:
        for p, t in originals.items():
            p.write_text(t, encoding="utf-8", newline="\n")

    (out_dir / "defects.json").write_text(json.dumps(results, indent=2), encoding="utf-8")
    print("RESTORED", flush=True)


if __name__ == "__main__":
    main()
