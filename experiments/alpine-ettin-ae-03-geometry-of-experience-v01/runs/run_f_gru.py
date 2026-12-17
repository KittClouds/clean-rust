"""AE-03F for the learned specimen: restore the edge GRU in a fresh process."""
from __future__ import annotations

import hashlib
import io
import os
import subprocess
import sys
from pathlib import Path

import numpy as np
import torch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from ae03 import core, develop as dv  # noqa: E402

BANK = core.RAW.parent / "continuity"
KILL = 20
torch.set_num_threads(2)


def load(seed):
    m = dv.EdgeGRU()
    m.load_state_dict(torch.load(core.CKPT / f"gru_s{seed}.pt", weights_only=True))
    m.eval()
    return m


def child(seed: int, state_path: str, out_path: str) -> None:
    s = dv.streams("change", 120, 3600)
    state = torch.load(state_path, weights_only=True)
    with torch.no_grad():
        logm, _ = load(seed)(s, state, KILL, dv.T)
    torch.save(logm, out_path)


def main():
    BANK.mkdir(parents=True, exist_ok=True)
    s = dv.streams("change", 120, 3600)
    out = {}
    for seed in (31, 32, 33):
        m = load(seed)
        with torch.no_grad():
            full, _ = m(s)
            _, state = m(s, None, 0, KILL)
        reference = full[:, KILL:]
        arms = {"complete_hidden_state": state, "execution_only_zero_hidden": torch.zeros_like(state)}
        cell = {}
        for name, hidden in arms.items():
            sp, op = BANK / f"gru_{seed}_{name}.pt", BANK / f"gru_{seed}_{name}.out.pt"
            buf = io.BytesIO()
            torch.save(hidden.clone(), buf)
            sp.write_bytes(buf.getvalue())
            subprocess.run([sys.executable, __file__, "child", str(seed), str(sp), str(op)], check=True,
                           env={**os.environ, "PYTHONDONTWRITEBYTECODE": "1"})
            got = torch.load(op, weights_only=True)
            cell[name] = {"max_abs_log_marginal_difference": float((got - reference).abs().max()),
                          "argmax_mismatch_steps": int((got.argmax(-1) != reference.argmax(-1)).any(-1).sum()),
                          "steps": int(reference.shape[0] * reference.shape[1]), "state_bytes": len(buf.getvalue()),
                          "state_sha256": hashlib.sha256(buf.getvalue()).hexdigest()}
        out[f"s{seed}"] = cell
        print(seed, {k: (v["argmax_mismatch_steps"], v["steps"], v["max_abs_log_marginal_difference"]) for k, v in cell.items()})
    core.save_json("f_gru_restore_summary.json", out)


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "child":
        child(int(sys.argv[2]), sys.argv[3], sys.argv[4])
    else:
        main()
