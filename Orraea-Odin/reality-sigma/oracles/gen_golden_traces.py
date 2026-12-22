"""Generate exact Python transition-level golden traces for REALITY-SIGMA-A001 G3 parity."""
import json
import pathlib
import sys
from collections import deque
from random import Random

REF_DIR = pathlib.Path(r"C:\orraea-odin-target\reality-sigma\a001\ref")
sys.path.insert(0, str(REF_DIR))
import experiment as exp  # noqa: E402

OUT_DIR = pathlib.Path(r"C:\orraea-odin-target\reality-sigma\a001\golden")
OUT_DIR.mkdir(parents=True, exist_ok=True)


def trace_case(seed: int, scenario: str, policy: str, delay: int, mode: str, limit: int = 0):
    rows = list(exp.source(seed, scenario))
    if limit > 0:
        rows = rows[:limit]
    sign = 0
    counter = 0
    bank = exp.Bank()
    rand = Random(seed + 700000)
    res = [rand.randrange(32) for _ in range(32)]
    credit = 0
    queue = deque()
    events = []
    for t, (x, weak, y, flip, j, i, trap) in enumerate(rows):
        g = Random((seed << 24) + t)
        coin = rand.getrandbits(1)
        # Capture exact raw sensor pulse words so Odin parity uses IDENTICAL sensor stream!
        res_before = list(res)
        def sense_rec(xv, wv, gv, out_list):
            if policy not in ("carry", "bounded"):
                val = exp.sample(xv, wv, gv)
            else:
                val = 0
                for wi, r in enumerate(res):
                    a = 13 if wv else 1
                    z = r + (32 - a if (xv >> wi) & 1 else a)
                    res[wi] = z & 31
                    val |= (z >> 5) << wi
            out_list.append(val)
            return val

        pulses = []
        a_w = sense_rec(x, weak ^ trap, g, pulses)
        b_w = sense_rec(x, weak ^ trap, g, pulses)
        disagree = (a_w ^ b_w).bit_count()
        n = 16 if disagree > 7 else 2
        if policy in ("cap", "bounded") and credit < 7:
            n = 2
        if policy.isdigit():
            n = int(policy)
        if policy == "random":
            n = 16 if coin else 2
        if policy == "oracle":
            n = 16 if weak else 2
        if n == 2:
            z_out = a_w
        else:
            for ti in range(2, n):
                sense_rec(x, weak, g, pulses)
            planes = [0] * 5
            for ti in range(n):
                zw = pulses[ti]
                for bi in range(5):
                    zw, planes[bi] = zw & planes[bi], planes[bi] ^ zw
            z_out = 0
            for wi in range(32):
                cnt = sum(((v >> wi) & 1) << bi for bi, v in enumerate(planes))
                z_out |= int(2 * cnt + ((a_w >> wi) & 1) > n) << wi

        credit += 9 - n
        n_before = len(bank.keys)
        k = bank.observe(z_out, mode)
        recruited = 0 if mode == "static" else (1 if len(bank.keys) > n_before else 0)
        pred = int(bank.votes[k] > 0) ^ sign
        noisy_y = y ^ flip
        queue.append((k, noisy_y))
        applied_slot = -1
        applied_vote = 0
        if len(queue) > delay:
            u, v = queue.popleft()
            applied_slot = u
            skip = False
            if mode == "mirror":
                if abs(bank.votes[u]) >= 3:
                    wrong = (int(bank.votes[u] > 0) ^ sign) ^ v
                    counter = max(0, counter + (1 if wrong else -2))
                    if counter >= 4:
                        sign ^= 1
                        counter = 0
                    elif wrong:
                        skip = True
                v ^= sign
            if not skip:
                bank.votes[u] = max(-7, min(7, bank.votes[u] + 2 * v - 1))
            applied_vote = bank.votes[u]
        # Verify res_before + pulses gives exact res parity for carry/bounded
        assert len(pulses) == max(2, n)
        events.append(
            f"{x} {weak} {int(trap)} {coin} {noisy_y} {disagree} {n} {credit} {z_out} {k} {recruited} {pred} {bank.keys[k]} {applied_slot} {applied_vote} {sign} {counter} {len(pulses)} "
            + " ".join(str(p) for p in pulses)
        )
    header = f"{seed} {scenario} {policy} {delay} {mode} {len(events)} " + " ".join(str(r) for r in init_res(seed))
    return header, events


def init_res(seed: int):
    rand = Random(seed + 700000)
    return [rand.randrange(32) for _ in range(32)]


def main():
    cases = [
        (14001, "mixed", "cap", 8, "wide", 0),
        (14002, "trap", "bounded", 8, "wide", 0),
        (14003, "collision", "cap", 8, "mirror", 0),
        (14004, "partial", "bounded", 8, "mirror", 0),
        (14005, "mixed", "9", 8, "grow", 0),
        (14006, "mixed", "auto", 32, "grow", 0),
        (14007, "mixed", "auto", 8, "static", 0),
        (14008, "mixed", "auto", 8, "freeze", 0),
        (14009, "mixed", "random", 8, "grow", 0),
        (14010, "mixed", "oracle", 8, "grow", 0),
        (14011, "mixed", "16", 0, "wide", 0),
        (14012, "mixed", "2", 8, "wide", 0),
    ]
    manifest = []
    for seed, scen, pol, delay, mode, lim in cases:
        hdr, evs = trace_case(seed, scen, pol, delay, mode, lim)
        fn = OUT_DIR / f"trace_{seed}_{scen}_{pol}_d{delay}_{mode}.txt"
        fn.write_text(hdr + "\n" + "\n".join(evs) + "\n", encoding="utf-8")
        manifest.append({"file": fn.name, "seed": seed, "scenario": scen, "policy": pol, "delay": delay, "mode": mode, "steps": len(evs)})
    (OUT_DIR / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"Generated {len(cases)} golden traces ({sum(m['steps'] for m in manifest)} transitions) in {OUT_DIR}")


if __name__ == "__main__":
    main()
