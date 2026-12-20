"""AE-03F: cold continuation of an acquiring learner, in separate processes.

Execution state e = one source per output (what is needed to answer now).
Developmental state d = belief, seen capture ids, clocks.
Pending = observations whose outcome has not arrived. Delayed by D steps.
"""
from __future__ import annotations

import hashlib
import hmac
import json
import os
import secrets
import subprocess
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from ae03 import core, develop as dv  # noqa: E402

BANK = core.RAW.parent / "continuity"
MAGIC = b"AE03"
GENERATION = "ae03-continuity-v1"
HAZARD, TASKS, KILL, DELAYS = 0.025, 120, 20, (0, 1, 2, 4, 8)
ARMS = ("CR1", "CR2", "CR3", "CTL_RESET", "CTL_CORRUPT", "CTL_STALE")


class Learner:
    def __init__(self):
        self.belief = np.full(dv.H, 1.0 / dv.H)
        self.seen: set = set()
        self.pending: list = []      # [due_step, xi, y, capture]
        self.step = 0                # external experience clock
        self.updates = 0             # developmental generation: evidence actually used

    def tick(self, event, delay):
        """event = (xi, y, capture) offered this step; its outcome lands `delay` steps later."""
        if event is not None:
            self.pending.append([self.step + delay, int(event[0]), [int(v) for v in event[1]], int(event[2])])
        for item in [p for p in self.pending if p[0] <= self.step]:
            self.pending.remove(item)
            _, xi, y, capture = item
            if capture in self.seen:
                continue
            self.seen.add(capture)
            b = (1 - HAZARD) * self.belief + HAZARD / dv.H
            b = b * dv.likelihood(np.array([xi]), np.array([y]))[0]
            self.belief = b / b.sum()
            self.updates += 1
        self.step += 1

    def point(self):
        marg = np.einsum("h,jha->ja", self.belief, dv.MARG)
        return marg.argmax(1).tolist()


def sections(l: Learner) -> dict:
    return {"e": l.point(), "belief": l.belief.tolist(), "seen": sorted(l.seen), "pending": l.pending,
            "step": l.step, "updates": l.updates}


def seal(l: Learner, arm: str, key: bytes) -> bytes:
    s = sections(l)
    keep = {"CR1": ["e", "step"], "CR2": ["e", "belief", "seen", "step", "updates"], "CR3": list(s)}.get(arm, list(s))
    body = {"generation": GENERATION, "arm": arm, "declared": keep, "pending_count": len(s["pending"]) if "pending" in keep else None,
            "state": {k: s[k] for k in keep}}
    payload = json.dumps(body, sort_keys=True).encode()
    return MAGIC + hmac.new(key, payload, hashlib.sha256).digest() + payload


def restore(blob: bytes, key: bytes) -> Learner:
    if len(blob) < 36 or blob[:4] != MAGIC:
        raise ValueError("bad header")
    tag, payload = blob[4:36], blob[36:]
    if not hmac.compare_digest(tag, hmac.new(key, payload, hashlib.sha256).digest()):
        raise ValueError("authentication failed")
    body = json.loads(payload)
    if body["generation"] != GENERATION:
        raise ValueError("incompatible generation")
    state = body["state"]
    if sorted(state) != sorted(body["declared"]):
        raise ValueError("sections differ from declaration")
    if body["pending_count"] is not None and len(state.get("pending", [])) != body["pending_count"]:
        raise ValueError("pending queue incomplete")
    for item in state.get("pending", []):
        if len(item) != 4 or len(item[2]) != dv.N:
            raise ValueError("unknown pending entry")
    l = Learner()
    l.step = state["step"]
    if "belief" in state:
        l.belief = np.array(state["belief"])
        l.seen = set(state["seen"])
        l.updates = state["updates"]
    else:                                # execution only: all mass on the stored point
        l.belief = (dv.MAPS == np.array(state["e"])).all(1).astype(float)
    l.pending = [list(p) for p in state.get("pending", [])]
    return l


def event_at(s, i, t):
    return (s["xi"][i, t], s["y"][i, t], s["capture"][i, t])


def continue_stream(l: Learner, events, delay, drain):
    trace = []
    for ev in events:
        l.tick(ev, delay)
        trace.append({"point": l.point(), "belief": np.round(l.belief, 12).tolist(), "updates": l.updates})
    for _ in range(drain):
        l.tick(None, delay)
        trace.append({"point": l.point(), "belief": np.round(l.belief, 12).tolist(), "updates": l.updates})
    return trace


def child(job_path: str, key_path: str) -> None:
    job = json.loads(Path(job_path).read_text())
    key = bytes.fromhex(Path(key_path).read_text())
    out = {}
    for name, item in job["items"].items():
        try:
            l = restore(bytes.fromhex(item["bundle"]), key)
        except Exception as exc:                       # rejected bundles are the result
            out[name] = {"rejected": str(exc)}
            continue
        arm = item.get("arm")
        if arm == "CTL_RESET":
            l.belief, l.seen = np.full(dv.H, 1.0 / dv.H), set()
        if arm == "CTL_CORRUPT":
            l.belief = np.random.default_rng(item["task"]).dirichlet(np.ones(dv.H))
        out[name] = {"trace": continue_stream(l, [tuple(e) for e in item["future"]], item["delay"], item["drain"])}
    Path(job_path + ".out").write_text(json.dumps(out))


def run_child(items, tag, key_path):
    path = BANK / f"job_{tag}.json"
    path.write_text(json.dumps({"items": items}))
    subprocess.run([sys.executable, __file__, "child", str(path), str(key_path)], check=True,
                   env={**os.environ, "PYTHONDONTWRITEBYTECODE": "1", "OMP_NUM_THREADS": "4"})
    return json.loads(Path(str(path) + ".out").read_text())


def plain(ev):
    return [int(ev[0]), [int(v) for v in ev[1]], int(ev[2])]


def main():
    BANK.mkdir(parents=True, exist_ok=True)
    key = secrets.token_bytes(32)                      # test key for this run only
    key_path = BANK / "test_mac.key"
    key_path.write_text(key.hex())
    truth_q = np.random.default_rng(5).integers(0, len(dv.X), (TASKS, 8))
    results, rows = {}, []
    for condition in ("change", "replay", "stable"):
        s = dv.streams(condition, TASKS, 3500 + dv.CONDITIONS.index(condition))
        s["queries"] = truth_q
        for delay in DELAYS:
            ref, items = {}, {}
            for i in range(TASKS):
                l = Learner()
                for t in range(KILL):
                    l.tick(event_at(s, i, t), delay)
                    if t == KILL - 6:
                        stale = seal(l, "CR3", key)
                future = [plain(event_at(s, i, t)) for t in range(KILL, dv.T)]
                for arm in ARMS:
                    bundle = stale if arm == "CTL_STALE" else seal(l, arm if arm.startswith("CR") else "CR3", key)
                    if arm == "CTL_STALE":          # stale belief, current clock and queue
                        old = restore(stale, key)
                        old.step, old.pending = l.step, [list(p) for p in l.pending]
                        bundle = seal(old, "CR3", key)
                    items[f"{arm}|{i}"] = {"bundle": bundle.hex(), "arm": arm, "task": i, "future": future, "delay": delay, "drain": delay}
                ref[i] = continue_stream(l, [tuple(e) for e in future], delay, delay)   # CR0, uninterrupted
            out = run_child(items, f"{condition}_{delay}", key_path)
            cell = {}
            for arm in ("CR0",) + ARMS:
                mism = steps = bit = 0
                final, equal_dev = [], 0
                for i in range(TASKS):
                    trace = ref[i] if arm == "CR0" else out[f"{arm}|{i}"]["trace"]
                    mism += sum(a["point"] != b["point"] for a, b in zip(trace, ref[i]))
                    bit += sum(a["belief"] == b["belief"] for a, b in zip(trace, ref[i]))
                    equal_dev += trace[-1]["updates"] == ref[i][-1]["updates"]
                    steps += len(ref[i])
                    truth = dv.OUT[s["truth"][i, -1], truth_q[i]]
                    pred = dv.OUT[int(np.flatnonzero((dv.MAPS == trace[-1]["point"]).all(1))[0]), truth_q[i]]
                    final.append(float((pred == truth).all(1).mean()))
                cell[arm] = {"trajectory_mismatches": mism, "steps": steps, "belief_bit_equal_steps": bit,
                             "update_count_equal_tasks": equal_dev, "final_accuracy": float(np.mean(final))}
                rows.append({"condition": condition, "delay": delay, "arm": arm, **cell[arm]})
            results[f"{condition}/D={delay}"] = cell
            print(condition, delay, {a: (c["trajectory_mismatches"], round(c["final_accuracy"], 3)) for a, c in cell.items()}, flush=True)

    # integrity: every tampered or incompatible bundle must be refused
    s = dv.streams("change", 1, 3999)
    l = Learner()
    for t in range(KILL):
        l.tick(event_at(s, 0, t), 4)
    good = seal(l, "CR3", key)
    payload = json.loads(good[36:])

    def resign(body, k=key):
        p = json.dumps(body, sort_keys=True).encode()
        return MAGIC + hmac.new(k, p, hashlib.sha256).digest() + p

    def edit(fn):
        body = json.loads(json.dumps(payload))
        fn(body)
        return body

    attacks = {
        "flip_header": bytes([good[0] ^ 1]) + good[1:],
        "flip_tag": good[:10] + bytes([good[10] ^ 1]) + good[11:],
        "truncated_half": good[: len(good) // 2],
        "truncated_one_byte": good[:-1],
        "appended_byte": good + b" ",
        "wrong_key": resign(payload, secrets.token_bytes(32)),
        "wrong_generation_validly_signed": resign(edit(lambda b: b.update(generation="ae03-continuity-v0"))),
        "pending_dropped_validly_signed": resign(edit(lambda b: b["state"].pop("pending"))),
        "pending_shortened_validly_signed": resign(edit(lambda b: b["state"]["pending"].pop())),
        "unknown_pending_validly_signed": resign(edit(lambda b: b["state"]["pending"].__setitem__(0, [1, 2]))),
    }
    for section in ("belief", "seen", "pending", "step", "updates", "e"):
        needle = f'"{section}": '.encode()
        at = good.index(needle) + len(needle) + 1
        attacks[f"flip_in_{section}"] = good[:at] + bytes([good[at] ^ 1]) + good[at + 1:]
    out = run_child({k: {"bundle": v.hex(), "future": [], "delay": 0, "drain": 0} for k, v in attacks.items()}, "tamper", key_path)
    tamper = {k: out[k].get("rejected", "ACCEPTED") for k in attacks}
    assert len(payload["state"]["pending"]) > 0

    # duplicates delivered after restore, and retraction
    dup = {}
    for arm in ("CR3", "CR1"):
        l = Learner()
        for t in range(KILL):
            l.tick(event_at(s, 0, t), 0)
        r = restore(seal(l, arm, key), key)
        before = r.belief.copy()
        for t in range(5, 10):
            r.tick(event_at(s, 0, t), 0)
        dup[arm] = {"belief_change_after_replaying_five_old_captures": float(np.abs(r.belief - before).sum())}
    retract = {}
    st = dv.streams("stable", TASKS, 3998)
    for hazard in (0.0, HAZARD):
        gap, flips = [], 0
        for i in range(TASKS):
            lik = [dv.likelihood(st["xi"][i, t:t + 1], st["y"][i, t:t + 1])[0] for t in range(KILL)]

            def run(skip):
                b = np.full(dv.H, 1.0 / dv.H)
                for t, l_t in enumerate(lik):
                    if t != skip:
                        b = (1 - hazard) * b + hazard / dv.H
                        b = b * l_t
                        b /= b.sum()
                return b

            divided = run(None) / lik[3]
            divided /= divided.sum()
            replayed = run(3)
            gap.append(float(0.5 * np.abs(divided - replayed).sum()))
            flips += divided.argmax() != replayed.argmax()
        retract[str(hazard)] = {"mean_tv_divide_out_vs_replay_history": float(np.mean(gap)), "max_tv": float(np.max(gap)), "mode_differs": int(flips)}
    size = len(good)
    core.save_json("COLD-RESTORATION-RECEIPTS.json", {
        "schema": "ae03.cold_restoration/1", "tasks": TASKS, "kill_after_step": KILL, "delays": DELAYS, "hazard": HAZARD,
        "generation": GENERATION, "bundle_bytes": size, "cells": results, "tamper": tamper,
        "tamper_rejected": sum(v != "ACCEPTED" for v in tamper.values()), "tamper_total": len(tamper),
        "duplicates_after_restore": dup, "retraction": retract})
    core.save_raw("f_continuity_rows.jsonl", rows)
    print("tamper rejected", sum(v != "ACCEPTED" for v in tamper.values()), "/", len(tamper))
    print({k: v for k, v in tamper.items() if v == "ACCEPTED"})
    print("duplicates", dup, "retraction", retract, "bundle bytes", size)


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "child":
        child(sys.argv[2], sys.argv[3])
    else:
        main()
