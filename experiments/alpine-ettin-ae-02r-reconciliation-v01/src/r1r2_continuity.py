"""AE-02R R1 (continuation semantics) and R2 (experience integrity).

Runs the frozen AE-02 H3_SEAM host read-only. The commissioned arm meanings are
restored; the historical AE-02 observations are not relabelled.

  CR0  uninterrupted acquired specimen (never serialized)
  CR1  cold restore of execution state only        (e_fast, e_slow)
  CR2  cold restore of declared exec + dev state   (e_fast, e_slow, d_clock)
  CR3  cold restore of the complete bundle         (e, d, pending feedback)
  CTL_RESET    zero state      CTL_CORRUPT  rolled execution memory
  CTL_STALE_D  complete bundle but d taken from before phase B

Every restore arm runs in a fresh interpreter from an HMAC-authenticated bundle
whose MAC covers every byte, including the pending queue.
"""
from __future__ import annotations

import hashlib
import hmac
import io
import json
import os
import random
import secrets
import subprocess
import sys
from pathlib import Path

import torch

EXP = Path(__file__).resolve().parents[2]
AE02 = EXP / "alpine-ettin-ae-02-geometry-of-meaning-v01"
HERE = EXP / "alpine-ettin-ae-02r-reconciliation-v01"
BANK = Path(r"D:\Kinetic-Kammi\Research-Banks\AE-02R")
CKPT = Path(r"D:\Kinetic-Kammi\Research-Banks\AE-02\checkpoints")
sys.path.insert(0, str(AE02 / "python"))
from ae02.hosts_and_continuity import NonlinearHostOrgan  # noqa: E402

SEEDS = (20261207, 20261208, 20261209)
N_TASKS = 120
DELAYS = (0, 1, 2, 4, 8)
KILL_AFTER = 3          # process terminates after this many future steps
ARMS = ("CR1", "CR2", "CR3", "CTL_RESET", "CTL_CORRUPT", "CTL_STALE_D")
LAWFUL, NOISY = 0, 1
# name -> source coordinates over formal args (0 = Empty, k = arg k-1)
OPS = {"SWAP": (2, 1), "COPY01": (1, 1), "COPY10": (2, 2), "MOVE01": (0, 1), "MOVE10": (2, 0), "CLEAR0": (0,)}

torch.set_num_threads(4)


def load_model(seed: int) -> NonlinearHostOrgan:
    m = NonlinearHostOrgan("H3_SEAM", edge_dim=24, regime="GUARDED")
    m.load_state_dict(torch.load(CKPT / f"H3_SEAM__GUARDED__s{seed}.pt", map_location="cpu"))
    m.eval()
    return m


# ---------------------------------------------------------------- events
def make_event(rng: random.Random, verb: int, coords, authority=LAWFUL, corrupt=False):
    """One observed application of `coords` to a random 4-slot world."""
    args = rng.sample(range(4), len(coords))
    world = [rng.randint(1, 6) for _ in range(4)]
    out = list(world)
    for j, c in enumerate(coords):
        out[args[j]] = 0 if c == 0 else world[args[c - 1]]
    if corrupt:  # claims every operand was cleared
        for a in args:
            out[a] = 0
    return {"verb": verb, "args": args, "init": world, "final": out, "auth": authority}


def to_batch(events):
    """events: list (one per task) of event or None -> AE-02 support tensors, S=1."""
    B = len(events)
    init = torch.zeros((B, 1, 6), dtype=torch.long)
    fin = torch.zeros((B, 1, 6), dtype=torch.long)
    avail = torch.zeros((B, 1))
    args = torch.full((B, 1, 4), -1, dtype=torch.long)
    auth = torch.full((B, 1), 2, dtype=torch.long)
    valid = torch.zeros((B, 1), dtype=torch.bool)
    verb = torch.full((B, 1), -1, dtype=torch.long)
    for b, ev in enumerate(events):
        if ev is None:
            continue
        init[b, 0, :4] = torch.tensor([v + 1 for v in ev["init"]])
        fin[b, 0, :4] = torch.tensor([v + 1 for v in ev["final"]])
        avail[b, 0] = 1.0
        args[b, 0, : len(ev["args"])] = torch.tensor(ev["args"])
        auth[b, 0] = ev["auth"]
        valid[b, 0] = True
        verb[b, 0] = ev["verb"]
    return {"support_initial_obs": init, "support_final_obs": fin, "support_final_avail": avail,
            "support_args": args, "support_authority_id": auth, "support_valid": valid, "support_verb_idx": verb}


def step(model, state, events):
    with torch.no_grad():
        out = model.step_experience(to_batch(events), init_state=state, trust_gated_plasticity=True)
    return (out["e_fast"], out["e_slow"], out["d_clock"])


def decode(model, state, truths):
    """truths[b][verb] = coords. Returns per-task list of correct flags and decoded coords."""
    with torch.no_grad():
        logits = model.corresp.edge_head(state[0]).squeeze(-1)  # [B, V, 4, 5]
    decoded, correct = [], []
    for b, t in enumerate(truths):
        d, c = [], []
        for verb in sorted(t):
            coords = t[verb]
            k = len(coords)
            pick = tuple(int(logits[b, verb, j, : k + 1].argmax()) for j in range(k))
            d.append(pick)
            c.append(pick == tuple(coords))
        decoded.append(d)
        correct.append(c)
    return decoded, correct


# ---------------------------------------------------------------- R1
def build_tasks(rng: random.Random):
    tasks = []
    names = list(OPS)
    for _ in range(N_TASKS):
        tasks.append({v: OPS[rng.choice(names)] for v in range(6)})  # verbs 0,1=A 2,3=B 4,5=C
    return tasks


def phase_ab(model, tasks, rng):
    state = model.init_three_clock_state(len(tasks), "cpu")
    stale_d = None
    for verb in (0, 1, 0, 1):
        state = step(model, state, [make_event(rng, verb, t[verb]) for t in tasks])
    stale_d = state[2].clone()
    for verb in (2, 3, 2, 3):
        state = step(model, state, [make_event(rng, verb, t[verb]) for t in tasks])
    return state, stale_d


def future_stream(tasks, rng):
    """Eight issued experiences: acquire C, corroborate A and B, one corrupted report."""
    plan = [(4, LAWFUL, False), (5, LAWFUL, False), (0, LAWFUL, False), (2, NOISY, True),
            (4, LAWFUL, False), (3, LAWFUL, False), (5, LAWFUL, False), (1, NOISY, True)]
    return [[make_event(rng, v, t[v], a, c) for t in tasks] for v, a, c in plan]


def run_steps(model, state, pending, issued, start, stop, delay):
    """Advance logical steps [start, stop). Step i issues experience i (if any) and
    delivers everything due at step i. Returns state, pending, trajectory."""
    traj = []
    for i in range(start, stop):
        if i < len(issued):
            pending.append({"due": i + delay, "events": issued[i]})
        due = [p for p in pending if p["due"] <= i]
        pending = [p for p in pending if p["due"] > i]
        for p in due:
            state = step(model, state, p["events"])
        traj.append(state)
    return state, pending, traj


def summarise(model, traj, tasks):
    rows = []
    for state in traj:
        decoded, correct = decode(model, state, tasks)
        rows.append({"decoded": decoded, "correct": correct,
                     "e_sha": hashlib.sha256(state[0].numpy().tobytes()).hexdigest(),
                     "d_sha": hashlib.sha256(state[2].numpy().tobytes()).hexdigest()})
    return rows


def pack(key: bytes, payload: dict) -> bytes:
    buf = io.BytesIO()
    torch.save(payload, buf)
    body = buf.getvalue()
    return b"AE2R" + hmac.new(key, body, hashlib.sha256).digest() + body


def unpack(key: bytes, blob: bytes) -> dict:
    if blob[:4] != b"AE2R" or len(blob) < 36:
        raise ValueError("BadMagicOrTruncated")
    tag, body = blob[4:36], blob[36:]
    if not hmac.compare_digest(tag, hmac.new(key, body, hashlib.sha256).digest()):
        raise ValueError("HmacMismatch")
    return torch.load(io.BytesIO(body), weights_only=False)


def child(seed: int, arm: str, bundle: str, key_path: str, out: str) -> None:
    model = load_model(seed)
    p = unpack(Path(key_path).read_bytes(), Path(bundle).read_bytes())
    if p["parent_checkpoint_sha256"] != hashlib.sha256((CKPT / f"H3_SEAM__GUARDED__s{seed}.pt").read_bytes()).hexdigest():
        raise ValueError("WrongParentGeneration")
    e_fast, e_slow, d = p["e_fast"], p["e_slow"], p["d_clock"]
    pending = p["pending"]
    if arm == "CR1":
        d, pending = torch.zeros_like(d), []
    elif arm == "CR2":
        pending = []
    elif arm == "CTL_RESET":
        e_fast, e_slow, d, pending = torch.zeros_like(e_fast), torch.zeros_like(e_slow), torch.zeros_like(d), []
    elif arm == "CTL_CORRUPT":
        e_fast, e_slow = torch.roll(e_fast, 1, dims=1), torch.roll(e_slow, 1, dims=1)
    elif arm == "CTL_STALE_D":
        d = p["stale_d"]
    elif arm != "CR3":
        raise ValueError(arm)
    _, _, traj = run_steps(model, (e_fast, e_slow, d), pending, p["remaining_issued"], p["next_step"], p["end_step"], p["delay"])
    Path(out).write_text(json.dumps(summarise(model, traj, p["tasks"])), encoding="utf-8")


def compare(ref, got, tasks):
    """Per-arm continuation metrics against the uninterrupted specimen."""
    n_steps = len(ref)
    mism = sum(ref[s]["decoded"][b] != got[s]["decoded"][b] for s in range(n_steps) for b in range(len(tasks)))
    final = got[-1]["correct"]
    group = lambda ix: sum(final[b][i] for b in range(len(tasks)) for i in ix) / (len(ix) * len(tasks))  # noqa: E731
    return {
        "trajectory_task_step_mismatches_vs_CR0": mism,
        "trajectory_task_steps": n_steps * len(tasks),
        "exec_state_bit_equal_steps": sum(ref[s]["e_sha"] == got[s]["e_sha"] for s in range(n_steps)),
        "dev_state_bit_equal_steps": sum(ref[s]["d_sha"] == got[s]["d_sha"] for s in range(n_steps)),
        "steps": n_steps,
        "final_retention_A": group((0, 1)),
        "final_retention_B": group((2, 3)),
        "final_acquisition_C": group((4, 5)),
        "final_all_correct_task_rate": sum(all(f) for f in final) / len(tasks),
        "per_step_verb_accuracy": [round(sum(sum(c) for c in r["correct"]) / (6 * len(tasks)), 4) for r in got],
    }


def run_r1(key: bytes) -> dict:
    key_path = BANK / "r1_test_mac.key"
    key_path.write_bytes(key)
    results = []
    tamper = []
    for seed in SEEDS:
        model = load_model(seed)
        ck_sha = hashlib.sha256((CKPT / f"H3_SEAM__GUARDED__s{seed}.pt").read_bytes()).hexdigest()
        for delay in DELAYS:
            rng = random.Random(seed * 100 + delay)
            tasks = build_tasks(rng)
            state, stale_d = phase_ab(model, tasks, rng)
            acquired = decode(model, state, tasks)[1]
            issued = future_stream(tasks, rng)
            end = len(issued) + delay  # drain the queue
            # CR0: uninterrupted
            _, _, traj0 = run_steps(model, state, [], issued, 0, end, delay)
            # normalise through JSON so tuples and lists compare equal to child output
            ref = json.loads(json.dumps(summarise(model, traj0, tasks)[KILL_AFTER:]))
            # run to the kill point, then serialize everything
            st_k, pend_k, _ = run_steps(model, state, [], issued, 0, KILL_AFTER, delay)
            payload = {"e_fast": st_k[0], "e_slow": st_k[1], "d_clock": st_k[2], "stale_d": stale_d,
                       "pending": pend_k, "remaining_issued": issued, "next_step": KILL_AFTER, "end_step": end,
                       "delay": delay, "tasks": tasks, "parent_checkpoint_sha256": ck_sha}
            blob = pack(key, payload)
            bpath = BANK / f"r1_s{seed}_D{delay}.bundle"
            bpath.write_bytes(blob)
            arms = {}
            for arm in ARMS:
                out = BANK / f"r1_s{seed}_D{delay}_{arm}.json"
                subprocess.run([sys.executable, __file__, "child", str(seed), arm, str(bpath), str(key_path), str(out)],
                               check=True, env={**os.environ, "PYTHONDONTWRITEBYTECODE": "1"})
                arms[arm] = compare(ref, json.loads(out.read_text(encoding="utf-8")), tasks)
            arms["CR0"] = compare(ref, ref, tasks)
            results.append({"seed": seed, "delay": delay, "pending_events_at_kill": len(pend_k),
                            "acquired_AB_accuracy_before_future": sum(sum(c[:4]) for c in acquired) / (4 * len(tasks)),
                            "arms": arms})
            if delay == 8:
                for label, pos in (("header_tag", 10), ("body_start", 40), ("body_middle", len(blob) // 2), ("last_byte", len(blob) - 1)):
                    bad = bytearray(blob)
                    bad[pos] ^= 0x01
                    try:
                        unpack(key, bytes(bad))
                        tamper.append({"seed": seed, "case": label, "rejected": False})
                    except Exception as e:  # noqa: BLE001
                        tamper.append({"seed": seed, "case": label, "rejected": True, "error": type(e).__name__})
                try:
                    unpack(key, blob[:-100])
                    tamper.append({"seed": seed, "case": "truncated", "rejected": False})
                except Exception as e:  # noqa: BLE001
                    tamper.append({"seed": seed, "case": "truncated", "rejected": True, "error": type(e).__name__})
        print("R1 seed", seed, "done", flush=True)
    return {"schema": "ae02r.r1_continuity/1", "n_tasks_per_cell": N_TASKS, "kill_after_step": KILL_AFTER,
            "cells": results, "tamper": tamper}


# ---------------------------------------------------------------- R2
def run_r2() -> dict:
    horizons = (1, 2, 4, 8, 16, 32)
    kinds = ("replay_identical", "entailed_same_args", "independent_corroboration", "correlated_noise_replay",
             "independent_noise", "alternating_conflict", "semantic_change", "internal_ticks")
    rows = []
    for seed in SEEDS:
        model = load_model(seed)
        names = list(OPS)
        for kind in kinds:
            rng = random.Random(seed * 7 + kinds.index(kind))
            tasks = [{0: OPS[rng.choice(names)]} for _ in range(N_TASKS)]
            if kind == "semantic_change":
                new = [{0: OPS[rng.choice([n for n in names if len(OPS[n]) == len(t[0]) and OPS[n] != t[0]] or [None])]}
                       if len(t[0]) == 2 else {0: t[0]} for t in tasks]
            state = model.init_three_clock_state(N_TASKS, "cpu")
            first = [make_event(rng, 0, t[0]) for t in tasks]
            state = step(model, state, first)
            state = step(model, state, [make_event(rng, 0, t[0]) for t in tasks])
            base = state
            base_acc = sum(c[0] for c in decode(model, base, tasks)[1]) / N_TASKS
            replay = [make_event(rng, 0, t[0]) for t in tasks]
            noise = [make_event(rng, 0, t[0], NOISY, True) for t in tasks]
            base_args = first
            for h in range(1, max(horizons) + 1):
                if kind == "replay_identical":
                    ev = replay
                elif kind == "entailed_same_args":
                    ev = []
                    for b, t in enumerate(tasks):
                        e = make_event(rng, 0, t[0])
                        # same operand slots as the first event, new values
                        world, args = e["init"], base_args[b]["args"]
                        out = list(world)
                        for j, c in enumerate(t[0]):
                            out[args[j]] = 0 if c == 0 else world[args[c - 1]]
                        ev.append({**e, "args": args, "final": out})
                elif kind == "independent_corroboration":
                    ev = [make_event(rng, 0, t[0]) for t in tasks]
                elif kind == "correlated_noise_replay":
                    ev = noise
                elif kind == "independent_noise":
                    ev = [make_event(rng, 0, t[0], NOISY, True) for t in tasks]
                elif kind == "alternating_conflict":
                    ev = [make_event(rng, 0, t[0], NOISY if h % 2 else LAWFUL, bool(h % 2)) for t in tasks]
                elif kind == "semantic_change":
                    ev = [make_event(rng, 0, n[0]) for n in new]
                else:
                    ev = [None] * N_TASKS
                state = step(model, state, ev)
                if h in horizons:
                    truth = new if kind == "semantic_change" else tasks
                    mask = [b for b in range(N_TASKS) if kind != "semantic_change" or new[b][0] != tasks[b][0]]
                    correct = decode(model, state, truth)[1]
                    old = decode(model, state, tasks)[1]
                    rows.append({"seed": seed, "kind": kind, "H": h, "n": len(mask),
                                 "acc_before": base_acc,
                                 "acc_current_truth": sum(correct[b][0] for b in mask) / len(mask),
                                 "acc_old_truth": sum(old[b][0] for b in mask) / len(mask),
                                 "state_l2_from_base": float((state[0] - base[0]).flatten(1).norm(dim=1).mean()),
                                 "d_trust_mean": float(state[2][:, 0, 1].mean()),
                                 "d_confirm_count_mean": float(state[2][:, 0, 0].mean())})
        print("R2 seed", seed, "done", flush=True)
    return {"schema": "ae02r.r2_experience/1", "n_tasks": N_TASKS, "horizons": list(horizons),
            "authority_channel_note": "host receives LAWFUL/NOISY only; authorized change and unannounced drift are the same input",
            "rows": rows}


def main() -> None:
    if len(sys.argv) > 1 and sys.argv[1] == "child":
        child(int(sys.argv[2]), *sys.argv[3:7])
        return
    BANK.mkdir(parents=True, exist_ok=True)
    r1 = run_r1(secrets.token_bytes(32))
    (HERE / "receipts" / "R1-CONTINUITY-RECEIPT.json").write_text(json.dumps(r1, indent=1), encoding="utf-8")
    if "r1only" in sys.argv:
        return
    r2 = run_r2()
    (HERE / "receipts" / "R2-EXPERIENCE-INTEGRITY-RECEIPT.json").write_text(json.dumps(r2, indent=1), encoding="utf-8")


if __name__ == "__main__":
    main()
