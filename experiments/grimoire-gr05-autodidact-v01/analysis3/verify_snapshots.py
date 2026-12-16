"""Loads every screen snapshot from disk; resumes each exp snapshot to the horizon and compares with the uninterrupted run."""
import json, pathlib, sys
camp = pathlib.Path(sys.argv[1]); R = pathlib.Path(sys.argv[2])
sys.path.insert(0, str(camp / "sidecar/ad3"))
import run3
from learner3 import Learner3
screen = json.load(open(R / "screen-exposed-a002.json"))
snaps = R / "screen-exposed-a002.snapshots"
resumed = bad = loaded = 0
for row in screen["rows"]:
    V, kind, seed = row["V"], row["kind"], row["seed"]
    run3.configure(V); sup = run3.get_support()
    hist = run3.make_history(kind, seed, screen["horizon"])
    want = row["snapshots"]["480"]
    for f in sorted(snaps.glob(f"V{V}-{kind}-{seed}-*.pkl")):
        L = Learner3.load(f, sup); L = L[0] if isinstance(L, tuple) else L; loaded += 1
        stem = f.stem.split(f"V{V}-{kind}-{seed}-")[1]
        if stem.startswith("exp-n") and stem[5:].isdigit():
            n = int(stem[5:])
            for t in hist[n:]:
                L.step(t)
            resumed += 1
            got = (L.digest(), len(L.laws), len(L.gaps), L.acq.as_dict())
            if got != (want["digest"], want["laws"], want["gaps"], want["acq"]):
                bad += 1
                print("MISMATCH", f.name, got[:3], (want["digest"], want["laws"], want["gaps"]), {k: (got[3][k], want["acq"][k]) for k in want["acq"] if got[3][k] != want["acq"][k]})
print(json.dumps({"snapshot_files_loaded": loaded, "exp_snapshots_resumed_to_480": resumed, "mismatches": bad}))
