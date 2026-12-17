"""Compact reproducible counterexamples behind the problems posed in the handoff."""
from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from ae03 import acquire as acq, core, develop as dv  # noqa: E402

OUT = ROOT / "lacey"


def write(name, obj):
    (OUT / name).write_text(json.dumps(obj, indent=1, default=float), encoding="utf-8")


def main():
    OUT.mkdir(exist_ok=True)
    # 1. factorisation boundary: from the coherence run
    write("L1_factorisation_boundary.json", json.loads((ROOT / "manifests" / "lacey_coherence_packet.json").read_text()))
    # 2. symmetry breaking: at a symmetric posterior an equivariant rule gives every slot the same value
    n, K = 4, 4
    p = core.factor_prior(n)
    constant = np.full((1, n), 1)
    distinct = np.arange(1, n + 1)[None]
    write("L2_symmetry_breaking.json", {"n": n, "K": K, "posterior": "uniform", "equal_values_input_eig_nats": acq.eig(p, constant, K, 0.0)[0],
                                        "distinct_values_input_eig_nats": acq.eig(p, distinct, K, 0.0)[0]})
    # 3. relaxation: a mixed input scores far more than its hard samples do on average
    def mixed_eig(w):
        pred = p[:, 1:] @ w
        pred[:, 0] += p[:, 0]
        return float(acq.entropy(pred).sum())
    uniform = np.zeros((n, K + 1))
    uniform[:, 1:] = 1.0 / K
    hard = [float(acq.eig(p, np.random.default_rng(i).integers(1, K + 1, (1, n)), K, 0.0)[0]) for i in range(200)]
    best = float(acq.eig(p, acq.input_pool(n, K), K, 0.0).max())
    write("L3_relaxed_information.json", {"all_slots_uniform_mixture_value": mixed_eig(uniform), "mean_of_hard_inputs": float(np.mean(hard)), "best_hard_input": best})
    # 4. replay versus corroboration: identical content, different numbers of measurements
    xi, y = int(core.input_index(np.array([1, 2, 3]), 3)), dv.OUT[5, core.input_index(np.array([1, 2, 3]), 3)]
    lik = dv.likelihood(np.array([xi]), y[None])[0]
    beliefs = {}
    for k in (1, 4):
        b = lik ** k
        beliefs[str(k)] = float((b / b.sum())[5])
    write("L4_replay_indistinguishability.json", {"observation": {"input": [1, 2, 3], "output": y.tolist()}, "stream_content": "four identical records",
                                                  "posterior_on_truth_if_one_measurement": beliefs["1"], "posterior_on_truth_if_four_measurements": beliefs["4"]})
    # 5. preservation-adaptation: constant hazard frontier
    write("L5_preservation_adaptation.json", json.loads((ROOT / "manifests" / "d_developmental_summary.json").read_text())["frontier"])
    # 6. retraction under switching: worst of 120 streams
    st = dv.streams("stable", 120, 3998)
    worst = None
    for i in range(120):
        liks = [dv.likelihood(st["xi"][i, t:t + 1], st["y"][i, t:t + 1])[0] for t in range(20)]
        def run(skip):
            b = np.full(dv.H, 1.0 / dv.H)
            for t, l in enumerate(liks):
                if t != skip:
                    b = (1 - 0.025) * b + 0.025 / dv.H
                    b = b * l
                    b /= b.sum()
            return b
        divided = run(None) / liks[3]
        divided /= divided.sum()
        replayed = run(3)
        tv = float(0.5 * np.abs(divided - replayed).sum())
        if worst is None or tv > worst["total_variation"]:
            worst = {"stream_seed": 3998, "stream": i, "retracted_step": 3, "hazard": 0.025, "total_variation": tv,
                     "inputs": st["xi"][i, :20].tolist(), "outputs": st["y"][i, :20].tolist(),
                     "mode_by_division": dv.MAPS[divided.argmax()].tolist(), "mode_by_history_replay": dv.MAPS[replayed.argmax()].tolist()}
    write("L6_retraction_under_switching.json", worst)
    # 7. adaptivity has no value for exact complete observations
    comparison = json.loads((ROOT / "manifests" / "b_secondary_comparisons.json").read_text())
    write("L7_zero_value_of_adaptivity.json", {k: v["saving_vs_fixed"] for k, v in comparison.items() if "saving_vs_fixed" in v and k != "T4_frozen_noise"})
    files = sorted(OUT.glob("L*.json"))
    manifest = {"schema": "ae03.lacey_packets/1", "reproduce": "python runs/run_lacey_packets.py",
                "packets": [{"file": f"lacey/{f.name}", "sha256": __import__("hashlib").sha256(f.read_bytes()).hexdigest()} for f in files]}
    (ROOT / "manifests" / "LACEY-COUNTEREXAMPLE-PACKET-MANIFEST.json").write_text(json.dumps(manifest, indent=1), encoding="utf-8")
    for f in files:
        if f.name.startswith(("L2", "L3", "L4", "L6")):
            print(f.name, {k: v for k, v in json.loads(f.read_text()).items() if k not in ("inputs", "outputs")})


if __name__ == "__main__":
    main()
