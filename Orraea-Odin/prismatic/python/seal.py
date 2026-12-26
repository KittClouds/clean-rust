"""Assembles receipts and manifests from what the build actually produced.
seal.py donors <out.json>        hashes of every read-only donor source file
seal.py receipts <build out dir> GATE-RECEIPT.json and COLD-H-RECEIPT.json
seal.py manifests                SOURCE-MANIFEST.json and ARTIFACT-MANIFEST.json, then checks them"""
import hashlib, json, pathlib, shutil, subprocess, sys
PKG = pathlib.Path(__file__).resolve().parents[1]
DONORS = ["mnemosyne-bc01", "kitsune-fst", "cbwa-v2", "dragonfly-spanner", "kitsune-trace"]  # compiled into the program
sha = lambda p: hashlib.sha256(pathlib.Path(p).read_bytes()).hexdigest()
def load(p): return json.loads(pathlib.Path(p).read_text(encoding="utf-8-sig"))
def save(p, d): pathlib.Path(p).write_text(json.dumps(d, indent=1) + "\n", encoding="utf-8", newline="\n")
def donors(): return {f"{d}/src/{f.relative_to(PKG.parent / d / 'src').as_posix()}": sha(f) for d in DONORS for f in sorted((PKG.parent / d / "src").rglob("*")) if f.is_file()}
def tree(h): return hashlib.sha256("".join(f"{v} {k}\n" for k, v in sorted(h.items())).encode()).hexdigest()
SOURCE = ("src", "gates", "cold", "cli", "tests", "python")

mode = sys.argv[1]
if mode == "donors": save(sys.argv[2], donors())
if mode == "receipts":
    out = pathlib.Path(sys.argv[2])
    env, before = load(out / "build.json"), load(out / "donors-before.json")
    gates = {g["gate"]: g for g in load(out / "run1" / "gates.json")["gates"]}
    scan, oracle, faults, timing = (load(out / n) for n in ("scan.json", "oracle.json", "mutations.json", "timing.json"))
    freeze = load(PKG / "receipts" / "FREEZE.json")
    now = tree({f"{d}/{f.name}": sha(f) for d in ("src", "gates") for f in (PKG / d).glob("*.odin")})
    # evidence goes in place first, because the negative results point at it
    (PKG / "benchmarks").mkdir(exist_ok=True); save(PKG / "benchmarks" / "NATIVE-TIMING.json", dict(host="AMD Zen 3, 16 threads, Windows 11", cpu_percent_before_after=env["cpu"], note="native clock readings; kept apart from work counts", **timing))
    for n in ("scan.json", "mutations.json", "oracle.json", "inherited.json", "tournament.json"): shutil.copyfile(out / n, PKG / "receipts" / ("FINAL-" + n.upper().replace(".JSON", ".json")))
    shutil.copyfile(out / "run1" / "gates.json", PKG / "receipts" / "FINAL-GATES.json")
    negative = load(PKG / "NEGATIVE-RESULTS.json")
    kept = all((PKG / f).exists() for n in negative["results"] + negative["failed_attempts"] for f in n["evidence"])
    same = (out / "run1" / "gates.json").read_bytes() == (out / "run2" / "gates.json").read_bytes()
    def gate(name, ok, measured, notes=()): return dict(name=name, verdict="PASS" if ok is True else ok or "FAIL", notes=list(notes), measured=measured)
    all_ = {
        "G00": gate("Build, source inventory and donor custody", before == donors() and len(before) > 0, dict(compiler=env["compiler"], build=env["build"], binary_sha256=env["binary_sha256"], unit_tests=env["unit_tests"], donor_files=len(before), donor_tree_sha256=tree(before), donors_unchanged=before == donors())),
        "G01": gate("Integer arithmetic hygiene and fixed-width bounds", scan["verdict"] == "PASS" and env["source_hits"] == 0, dict(source_hits=env["source_hits"], core_functions_scanned=scan["core_functions_seen"], core_instructions_scanned=scan["instructions"], forbidden_instructions=len(scan["forbidden_instructions"]), forbidden_calls=len(scan["forbidden_calls"]), same_instructions_seen_outside_the_core=scan["same_instructions_seen_outside_the_core"]))}
    all_.update({k: {x: y for x, y in g.items() if x != "gate"} for k, g in gates.items()})
    all_["G34"] = gate("Native performance and memory accounting", True if len(timing["bytes"]) > 15 and len(timing) > 25 else False, dict(host_cpu_percent_before_after=env["cpu"], receipt="benchmarks/NATIVE-TIMING.json", entries=len(timing) - 3))
    all_["G35"] = gate("Negative-result preservation", kept and len(negative["results"]) > 5, dict(negative_results=len(negative["results"]), failed_attempts=len(negative["failed_attempts"]), evidence_files_present=kept))
    all_["G36"] = gate("Artifact sealing and Workbench registration", "PARTIAL", dict(manifests=["SOURCE-MANIFEST.json", "ARTIFACT-MANIFEST.json"]), ["sealed here; registration happens after sealing and is recorded in WORKBENCH-RECEIPT.json, outside the manifest"])
    order = sorted(all_, key=lambda k: (k[0] == "S", k))
    ok = same and faults["planted"] == faults["caught"] and oracle["verdict"] == "PASS" and freeze["src_and_gates_sha256"] == now
    save(PKG / "GATE-RECEIPT.json", dict(package="prismatic-a001", editions=["PRISMATIC-A001: P01-P08", "PRISMATIC-\u03a9-V2: \u03a901-\u03a913 and the assembled loop"], authority="proposed", decision="HOLD", review="AI-only; no independent verification",
        evaluation_seed_block=load(out / "run1" / "gates.json")["evaluation_seed_block"], frozen_before_final_run=freeze["src_and_gates_sha256"] == now, two_runs_byte_identical=same, gates_json_sha256=sha(out / "run1" / "gates.json"),
        independent_python_oracle=oracle, inherited_figures="receipts/FINAL-INHERITED.json", settings_on_the_unseen_block="receipts/FINAL-TOURNAMENT.json", planted_faults=dict(planted=faults["planted"], caught=faults["caught"]),
        summary={v: [k for k in order if all_[k]["verdict"] == v] for v in ("PASS", "PARTIAL", "FAIL", "NOT_EXECUTED")}, gates={k: all_[k] for k in order}))
    save(PKG / "COLD-H-RECEIPT.json", dict(format="Mnemosyne A007 paged cold format (read-only dependency mnemosyne-bc01/src)", state_bytes=timing["bytes"]["saved__whole_state"], header_bytes=timing["bytes"]["saved__header"],
        header="magic, version, size, settings digest, body hash, header hash; 64-bit integers, no secrecy or authenticity claim", files={f.relative_to(out / "run1" / "cold").as_posix(): dict(bytes=f.stat().st_size, sha256=sha(f)) for f in sorted((out / "run1" / "cold").rglob("*")) if f.is_file() and "damage" not in f.parts},
        continuation=all_["G32"], rejection=all_["G33"], write_order="both files are written under temporary names, then renamed; the manifest last", timing_picoseconds={k: timing[k] for k in ("state_encode", "state_decode_checked")}))
    bad = [k for k in order if all_[k]["verdict"] == "FAIL"]
    print("GATES", {v: sum(g["verdict"] == v for g in all_.values()) for v in ("PASS", "PARTIAL", "FAIL")}, "CHECKS_OK", ok)
    sys.exit(bool(bad) or not ok)
if mode == "manifests":
    skip = {"SOURCE-MANIFEST.json", "ARTIFACT-MANIFEST.json", "WORKBENCH-RECEIPT.json"}
    files = [f for f in sorted(PKG.rglob("*")) if f.is_file() and f.name not in skip and "__pycache__" not in f.parts]
    entry = lambda f: dict(path=f.relative_to(PKG).as_posix(), bytes=f.stat().st_size, sha256=sha(f))
    src = [entry(f) for f in files if f.relative_to(PKG).parts[0] in SOURCE or f.suffix == ".ps1"]
    d = donors()
    save(PKG / "SOURCE-MANIFEST.json", dict(files=src, donors_read_only=dict(files=len(d), tree_sha256=tree(d), sha256=d)))
    rest = [entry(f) for f in files if entry(f) not in src] + [entry(PKG / "SOURCE-MANIFEST.json")]
    save(PKG / "ARTIFACT-MANIFEST.json", dict(files=rest, excluded=["ARTIFACT-MANIFEST.json (itself)", "WORKBENCH-RECEIPT.json (written after sealing)"]))
    bad = sum(sha(PKG / x["path"]) != x["sha256"] for x in src + rest)
    print(f"MANIFEST source={len(src)} artifacts={len(rest)} mismatches={bad} artifact_manifest_sha256={sha(PKG / 'ARTIFACT-MANIFEST.json')}")
    sys.exit(bool(bad))
