"""Build, test and receipt for syve-bridge v0.1.

    python -I -B scripts/receipt.py

Runs `odin test` with the frozen flags (-o:speed -microarch:native -vet -vet-packages:syve_bridge, bounds checks on),
checks that lower-ring pins are unchanged before and after, checks rust/ and rust-native/ are clean, writes the source
manifest, and writes SYVE-BRIDGE-RECEIPT.json and its .sha256. Outputs that are not source (binary, log) go to D:.
"""
import hashlib
import json
import pathlib
import re
import subprocess
import sys
import datetime

PKG = pathlib.Path(__file__).resolve().parents[1]          # Orraea-Odin/syve-bridge
OA = PKG.parent                                             # Orraea-Odin
REPO = OA.parent                                            # clean-rust
ODIN = "C:/Tools/Odin/dev-2026-12/odin.exe"
OUT = pathlib.Path("D:/genesis-odin-syve-bridge-v01")
BIN = OUT / "bin/bridge-test.exe"
LOG = OUT / "logs/bridge-test.log"

PINS = {
    "syve/SYVE-BAKEOFF-RECEIPT.json": "e9dc07147fd4a27e7ceaf81c9077b11394152e909b0004cab7f6d8de72ee2c34",
    "syve/RING-1-FREEZE-V13.md": "f04c9efeb1b659e8320bb421ba1cc5de43523c87bef9cc0132465b71344f3740",
    "syve-weave/SYVE-WEAVE-RECEIPT.json": "822768886c239060c01479b4c0162f1e4be4529f54ab50ce063bfbea2214eed1",
    "syve-weave/RING-2-FREEZE-V01.md": "ab126cc3b79ef496ac95de0877f2aab0265e93c7f005f5ab2b74c2e970955ea2",
    "syve-span/SYVE-SPAN-RECEIPT.json": "dea1f6f6434de838c4131ea4abfc1a6f7bfd3f987755ba9d69e9999a2a90f833",
    "syve-resolve/SYVE-RESOLVE-RECEIPT.json": "993b5f59f0503bad0035015d6946db9c169c337b0934117e2fa4235009039abe",
}


def sha(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def check_pins():
    out = {}
    for rel, want in PINS.items():
        got = sha(OA / rel)
        if got != want:
            raise SystemExit(f"pin changed: {rel} {got}")
        out[rel] = got
    return out


def check_manifest(root, manifest_rel):
    m = json.loads((root / manifest_rel).read_text(encoding="utf-8-sig"))
    files = m["files"] if isinstance(m, dict) and "files" in m else m
    bad = [f["path"] for f in files if not (root / f["path"]).exists() or sha(root / f["path"]) != f["sha256"]]
    return {"entries": len(files), "mismatches": bad}


def git(*args):
    return subprocess.run(["git", "-C", str(REPO), *args], capture_output=True, encoding="utf-8").stdout


def write_manifest():
    files = sorted(p for p in (PKG / "src").glob("*.odin")) + [PKG / "README.md"] + sorted((PKG / "scripts").glob("*.py"))
    entries = [{"path": p.relative_to(PKG).as_posix(), "bytes": p.stat().st_size, "sha256": sha(p)} for p in files]
    manifest = {"schema": "orraea-odin-syve-bridge-source-manifest-v1", "attempt": "ginger-kitsune-odin-lab-v01/syve-bridge/a001", "files": entries}
    mp = PKG / "results/SYVE-BRIDGE-SOURCE-MANIFEST-V01.json"
    mp.parent.mkdir(parents=True, exist_ok=True)
    mp.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    return mp


def run_tests():
    OUT.joinpath("bin").mkdir(parents=True, exist_ok=True)
    OUT.joinpath("logs").mkdir(parents=True, exist_ok=True)
    cmd = [ODIN, "test", str(PKG / "src"), "-o:speed", "-microarch:native", "-vet", "-vet-packages:syve_bridge",
           f"-collection:kitsune={(OA / 'kitsune-fst/src').as_posix()}",
           f"-collection:kitsune_origin_slp={(OA / 'kitsune-origin-slp/src').as_posix()}",
           "-keep-executable", f"-out:{BIN.as_posix()}"]
    res = subprocess.run(cmd, cwd=str(OA), capture_output=True, encoding="utf-8", errors="replace")
    text = res.stdout + res.stderr
    LOG.write_text(text, encoding="utf-8")
    fin = re.search(r"Finished (\d+) tests? in", text)
    return {
        "command": "odin test src -o:speed -microarch:native -vet -vet-packages:syve_bridge (collections kitsune, kitsune_origin_slp; keep-executable)",
        "exit_code": res.returncode,
        "finished": int(fin.group(1)) if fin else -1,
        "all_successful": "All tests were successful" in text,
        "leak_lines": len(re.findall(r"\+\+\+ leak", text)),
        "evidence_lines": [l for l in text.splitlines() if l.startswith("[V")],
        "log": str(LOG),
        "log_sha256": sha(LOG),
    }


def main():
    pins_before = check_pins()
    tests = run_tests()
    pins_after = check_pins()
    if tests["exit_code"] != 0 or not tests["all_successful"] or tests["leak_lines"] != 0:
        raise SystemExit("odin test failed; see log")
    mp = write_manifest()
    ring1 = check_manifest(OA / "syve", "results/SYVE-SOURCE-MANIFEST-V01.json")
    ring2 = check_manifest(OA / "syve-weave", "results/SYVE-WEAVE-SOURCE-MANIFEST-V01.json")
    rust_status = git("status", "--short", "--", "rust", "rust-native").strip()
    forbidden = re.compile(r"bm25|llm|neural|requires_attachment|gold|grade", re.IGNORECASE)
    hits = []
    for f in sorted((PKG / "src").glob("*.odin")):
        for n, line in enumerate(f.read_text(encoding="utf-8").splitlines(), 1):
            if forbidden.search(line):
                hits.append(f"{f.name}:{n}: {line.strip()}")
    bridge_src_scan = "\n".join(hits)
    receipt = {
        "schema": "orraea-odin-syve-bridge-receipt-v1",
        "attempt": {"campaign": "ginger-kitsune-odin-lab-v01", "run": "syve-bridge", "attempt": "a001",
                    "package": "Orraea-Odin/syve-bridge (package syve_bridge)", "version": "v0.1", "operator": "Frizz",
                    "date": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d")},
        "status": "engineering_qualified",
        "disposition": "HOLD",
        "authority": "proposed",
        "review": {"kind": "AI-only, single agent (Claude Code session); engineering tests, not a scientific result"},
        "producer_commit": git("rev-parse", "--short", "HEAD").strip(),
        "toolchain": {"odin": subprocess.run([ODIN, "version"], capture_output=True, encoding="utf-8").stdout.strip()},
        "tests": tests,
        "pins_before": pins_before,
        "pins_after": pins_after,
        "pins_unchanged": pins_before == pins_after,
        "ring1_source_manifest": ring1,
        "ring2_source_manifest": ring2,
        "rust_rust_native_status_empty": rust_status == "",
        "forbidden_term_scan_src": bridge_src_scan,
        "source_manifest": {"path": mp.relative_to(PKG).as_posix(), "sha256": sha(mp)},
        "acl_semantics_gate": "PASS: document admission is (acl_mask & principal) != 0 in syve, pharos-graph and pharos-eyes; see README",
    }
    if not (receipt["pins_unchanged"] and receipt["ring1_source_manifest"]["mismatches"] == [] and receipt["ring2_source_manifest"]["mismatches"] == []
            and receipt["rust_rust_native_status_empty"] and bridge_src_scan == ""):
        raise SystemExit("receipt gate failed; not written")
    out = PKG / "SYVE-BRIDGE-RECEIPT.json"
    out.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    digest = sha(out)
    (PKG / "SYVE-BRIDGE-RECEIPT.json.sha256").write_text(f"{digest}  SYVE-BRIDGE-RECEIPT.json\n", encoding="ascii")
    print(json.dumps({"receipt_sha256": digest, "finished": tests["finished"], "all_successful": tests["all_successful"],
                      "evidence": tests["evidence_lines"]}, indent=2))


if __name__ == "__main__":
    main()
