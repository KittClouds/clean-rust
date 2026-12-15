"""Frozen driver of the GR-04 terminal population (GR04-TERMINAL-CONTRACT.md).

A terminal run needs the Owner GO nonce; without it no terminal seed exists.

    python -I run_terminal.py --nonce "<nonce from the Owner GO>" --out <new-dir> [--resume]
    python -I run_terminal.py --rehearsal --out <new-dir>     (development seeds, one seed)
"""
import argparse
import ctypes
import datetime
import hashlib
import json
import pathlib
import shutil
import subprocess
import sys
import time

sys.dont_write_bytecode = True
ROOT = pathlib.Path(__file__).resolve().parents[1]
REPO = ROOT.parents[1]
MANIFEST = ROOT / "freeze" / "SOURCE-FREEZE.json"
DEVELOPMENT_SEEDS = [0x67040001, 0x67040002, 0x67040003]
MAX_ATTEMPTS = 6
MAX_ABORTS = 2
WORLDS = "48"
MEMORY_ARMS = ("B0", "B2", "B3", "B4", "P", "O")
COUNTED = ("outcome", "level", "correct", "holds_target", "classes", "classes_sampled", "generated", "admitted",
           "evaluated", "first_rank", "k0_steps", "expansions", "degenerate", "recruited")


def sha256(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def source_sha256(path):
    """Text files are hashed with LF line endings, so that a checkout cannot change the identity."""
    return hashlib.sha256(pathlib.Path(path).read_bytes().replace(b"\r\n", b"\n")).hexdigest()


def now():
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def write(path, value):
    pathlib.Path(path).write_text(json.dumps(value, indent=2) + "\n", encoding="utf-8", newline="\n")


def derive(manifest_sha, nonce, attempt):
    def one(role):
        text = f"GR04-TERMINAL|{manifest_sha}|{nonce}|{attempt}|{role}"
        return int.from_bytes(hashlib.sha256(text.encode("utf-8")).digest()[:8], "big")
    return [one("history"), one("tasks"), one("placebo")]


def verify_freeze():
    """Every frozen file and the frozen binary must be what the manifest records."""
    manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
    wrong = [f["path"] for f in manifest["files"]
             if not (REPO / f["path"]).is_file() or source_sha256(REPO / f["path"]) != f["sha256"]]
    binary = REPO / manifest["binary"]["path"]
    if not binary.is_file() or sha256(binary) != manifest["binary"]["sha256"]:
        wrong.append(manifest["binary"]["path"])
    if wrong:
        raise SystemExit("freeze mismatch, nothing run:\n  " + "\n  ".join(wrong))
    return manifest, binary, source_sha256(MANIFEST)


def peak_bytes(process):
    if sys.platform != "win32":
        return None

    class Counters(ctypes.Structure):
        _fields_ = [("cb", ctypes.c_uint32), ("faults", ctypes.c_uint32)] + [
            (n, ctypes.c_size_t) for n in ("peak_working_set", "working_set", "peak_paged", "paged",
                                           "peak_nonpaged", "nonpaged", "pagefile", "peak_pagefile")]

    counters = Counters()
    counters.cb = ctypes.sizeof(counters)
    get = ctypes.windll.psapi.GetProcessMemoryInfo
    get.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_uint32]
    ok = get(ctypes.c_void_p(int(process._handle)), ctypes.byref(counters), counters.cb)
    return counters.peak_working_set if ok else None


def phase(seed_dir, name, command):
    """Runs one process into `seed_dir/name`, once. A finished phase is kept; an unfinished one is
    set aside, never deleted, and run again with the same seed."""
    directory = seed_dir / name
    done = directory / "process.json"
    if done.exists():
        record = json.loads(done.read_text(encoding="utf-8"))
        if record["exit"] == 0:
            return directory
    if directory.exists():
        aborted = sorted(seed_dir.glob(name + ".aborted-*"))
        if len(aborted) >= MAX_ABORTS:
            raise SystemExit(f"{directory}: aborted {MAX_ABORTS} times; halted, no seed is replaced")
        directory.rename(seed_dir / f"{name}.aborted-{len(aborted) + 1}")
    directory.mkdir(parents=True)
    print(now(), seed_dir.name, name, flush=True)
    start = time.monotonic()
    with open(directory / "stdout.log", "wb") as out, open(directory / "stderr.log", "wb") as err:
        process = subprocess.Popen(command(directory), stdout=out, stderr=err, cwd=directory)
        code = process.wait()
    write(done, {"exit": code, "seconds": time.monotonic() - start, "peak_bytes": peak_bytes(process), "ended": now()})
    if code != 0:
        raise SystemExit(f"{directory}: exit {code}; rerun with --resume after the cause is understood")
    return directory


def counted(path):
    out = {}
    for line in pathlib.Path(path).read_text(encoding="utf-8").splitlines():
        r = json.loads(line)
        out[(r["arm"], r["task"])] = [r[k] for k in COUNTED]
    return out


def run_seed(binary, adjudicate, seed_dir, seeds):
    flags = ["--seeds", ",".join(map(str, seeds))]

    def run(mode, *extra):
        return lambda d: [str(binary), mode, str(d), *extra, *flags]

    certify = phase(seed_dir, "certify", run("certify", WORLDS))
    verdict = adjudicate.validity(adjudicate.load(certify / "w4-certificates.json"))
    write(seed_dir / "validity.json", verdict)
    if verdict["defects"]:
        raise SystemExit(f"{seed_dir}: harness defect; halted: {verdict['defects'][:5]}")
    if not verdict["valid"]:
        return verdict, None
    main = phase(seed_dir, "terminal", run("terminal", WORLDS))
    if adjudicate.load(main / "w4-certificates.json") != adjudicate.load(certify / "w4-certificates.json"):
        raise SystemExit(f"{seed_dir}: certificates differ between phases; halted")
    optimum = phase(seed_dir, "optimum", run("optimum", WORLDS))
    rows = counted(main / "w4-rows.jsonl")
    memory = {}
    for arm in MEMORY_ARMS:
        directory = phase(seed_dir, f"arm-{arm}", run(f"arm:{arm}", WORLDS, str(main)))
        alone = counted(directory / f"arm-{arm}.jsonl")
        differing = [k for k, v in alone.items() if rows[k] != v]
        if len(alone) != 128 or differing:
            raise SystemExit(f"{directory}: rows differ from the terminal run; halted: {differing[:5]}")
        memory[arm] = adjudicate.load(directory / "process.json")["peak_bytes"]
    write(seed_dir / "arm-memory.json", memory)
    # One directory with exactly what the adjudicator reads.
    result = seed_dir / "result"
    result.mkdir(exist_ok=True)
    for name in ("w1-acquisition.json", "w4-rows.jsonl", "w4-certificates.json", "reconstruction.json"):
        shutil.copyfile(main / name, result / name)
    shutil.copyfile(optimum / "b3-optimum.json", result / "b3-optimum.json")
    return verdict, result


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--nonce")
    ap.add_argument("--out", required=True)
    ap.add_argument("--resume", action="store_true")
    ap.add_argument("--rehearsal", action="store_true")
    a = ap.parse_args()
    if a.rehearsal == bool(a.nonce):
        raise SystemExit("exactly one of --nonce (terminal) or --rehearsal (development seeds)")

    if a.rehearsal:
        binary = ROOT / "workspace" / "target" / "freeze" / "grimoire-gr04-harness.exe"
        manifest_sha = None
    else:
        _, binary, manifest_sha = verify_freeze()
    sys.path.insert(0, str(ROOT / "scripts"))
    import adjudicate

    out = pathlib.Path(a.out).resolve()
    identity = {"rehearsal": a.rehearsal, "nonce": a.nonce, "manifest_sha256": manifest_sha,
                "binary_sha256": sha256(binary)}
    if (out / "run.json").exists():
        if not a.resume:
            raise SystemExit(f"{out} already holds a run; use --resume or a new directory")
        recorded = json.loads((out / "run.json").read_text(encoding="utf-8"))
        if any(recorded[k] != v for k, v in identity.items()):
            raise SystemExit("this directory belongs to a run with a different nonce, freeze or binary")
    else:
        out.mkdir(parents=True, exist_ok=True)
        if any(out.iterdir()):
            raise SystemExit(f"{out} is not empty")
        write(out / "run.json", {**identity, "started": now()})

    attempts, results = [], []
    wanted, limit = (1, 1) if a.rehearsal else (3, MAX_ATTEMPTS)
    for index in range(1, limit + 1):
        seeds = DEVELOPMENT_SEEDS if a.rehearsal else derive(manifest_sha, a.nonce, index)
        seed_dir = out / f"seed-{index}"
        seed_dir.mkdir(exist_ok=True)
        write(seed_dir / "seeds.json", {"attempt": index, "history": seeds[0], "tasks": seeds[1], "placebo": seeds[2]})
        verdict, result = run_seed(binary, adjudicate, seed_dir, seeds)
        attempts.append({"attempt": index, "seeds": seeds, "valid": verdict["valid"], "shortfalls": verdict["shortfalls"]})
        write(out / "attempts.json", attempts)
        if result is not None:
            results.append(result)
        if len(results) == wanted:
            break

    seeds = [adjudicate.adjudicate_seed(r) for r in results]
    for s, r in zip(seeds, results):
        s["directory"] = r.parent.name
        s["peak_bytes_by_arm"] = json.loads((r.parent / "arm-memory.json").read_text(encoding="utf-8"))
    disposition = adjudicate.disposition(seeds)
    if a.rehearsal:
        disposition = {"label": "REHEARSAL_NOT_A_RESULT", "as_if": disposition}
    write(out / "adjudication.json", {"attempts": attempts, "seeds": seeds, "disposition": disposition})
    listing = sorted(p for p in out.rglob("*") if p.is_file() and p.name != "outputs.sha256")
    (out / "outputs.sha256").write_text(
        "".join(f"{sha256(p)}  {p.relative_to(out).as_posix()}\n" for p in listing), encoding="utf-8", newline="\n")
    print(json.dumps(disposition, indent=2))


if __name__ == "__main__":
    main()
