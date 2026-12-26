"""Independent checker for act-law-a004. Standard library only.

Usage: python -I -B verify_act_law.py RUN_DIR
Reads act_law_run_raw.json and act_law_snapshot.bin and recomputes what they claim, with its own code for the four
grammars, the hidden worlds, the gate, the screening, Proposition 1 and the receipt chain.
"""
import hashlib, json, pathlib, sys

M64 = (1 << 64) - 1
SEED = 0xAC71A001_00000001


def mix64(z):
    z = ((z ^ (z >> 30)) * 0xbf58476d1ce4e5b9) & M64
    z = ((z ^ (z >> 27)) * 0x94d049bb133111eb) & M64
    return z ^ (z >> 31)


def law(atom, x0, x1, ctx):
    """(active, value) of one atom [grammar, var, flag, mask, lo, hi, m, b]."""
    g, var, flag, mask, lo, hi, m, b = atom
    x = x1 if var else x0
    if g == 0:
        on = x < lo if flag == 1 else x >= lo
        return on, m * x + b if on else 0
    if g == 1:
        on = lo <= x < hi
        return on, b if on else 0
    if g == 2:
        on = bin(ctx & mask).count("1") % 2 == flag
        return on, m * x + b if on else 0
    on = x0 >= lo
    return on, (m * x0 * x1) // (2 ** flag) if on else 0


def total(atoms, x0, x1, ctx):
    return sum(law(a, x0, x1, ctx)[1] for a in atoms)


# The hidden laws as written in the README, atoms in the same shape.
WORLDS = {
    "W1_ReLU": [[0, 0, 0, 0, 0, 0, 3, 0]],
    "W2_Band": [[1, 0, 0, 0, -4, 6, 0, 12]],
    "W3_Parity": [[2, 0, 1, 5, 0, 0, 2, 7]],
    "W4_SwiGLU": [[3, 0, 2, 0, 0, 0, 3, 0]],
    "W5_Composite": [[0, 0, 0, 0, 2, 0, 4, -3], [2, 1, 0, 10, 0, 0, -2, 9]],
    "P2_halfspace": [[0, 0, 0, 0, -3, 0, 7, -11]],
    "P2_interval": [[1, 0, 0, 0, -5, 3, 0, -19]],
    "P2_parity": [[2, 0, 1, 13, 0, 0, -5, 13]],
    "P2_bilinear": [[3, 0, 3, 0, -2, 0, 5, 0]],
}

problems = []
checks = 0


def check(ok, what):
    global checks
    checks += 1
    if not ok:
        problems.append(what)


def conserved(state, what):
    """laws + residual == observation, on every observation."""
    bad = sum(total(state["atoms"], o[0], o[1], o[2]) + o[4] != o[3] for o in state["obs"])
    check(bad == 0, f"{what}: {bad} observations not conserved")
    return sum(abs(o[4]) for o in state["obs"])


def held(i):
    return mix64(i + 1) & 1 == 1


def passes_gate(state, k):
    """Would law k be let in against the residual without it, judged on the held-out half?"""
    a = state["atoms"][k]
    delta = dmg = g_l1 = n = agree = disagree = 0
    for i, (x0, x1, ctx, y, e) in enumerate(state["obs"]):
        if not held(i):
            continue
        g = law(a, x0, x1, ctx)[1]
        if g == 0:
            continue
        before, after = abs(e + g), abs(e)
        n += 1
        g_l1 += abs(g)
        delta += before - after
        agree += after < before
        if after > before:
            disagree += 1
            dmg += after - before
    d = agree - disagree
    stat = n >= 8 and 4 * delta >= g_l1 and d > 0 and d * d >= 20 * n
    pure = n >= 10 and disagree == 0 and agree == n and delta == g_l1
    return (stat or pure) and delta > 2 * dmg


def worlds(raw):
    for s in raw["worlds"]:
        truth = WORLDS[s["name"]]
        left = conserved(s, s["name"])
        check(left == 0, f"{s['name']}: residual {left}")
        check(all(total(truth, o[0], o[1], o[2]) == o[3] for o in s["obs"]), f"{s['name']}: observations are not the stated world")
        wrong = sum(total(truth, a, b, c) != total(s["atoms"], a, b, c)
                    for a in range(-16, 16) for b in range(-16, 16) for c in range(16))
        check(wrong == 0, f"{s['name']}: differs from the hidden laws on {wrong} inputs")
        check(all(passes_gate(s, k) for k in range(len(s["atoms"]))), f"{s['name']}: a kept law does not pass the gate")
    check(len(raw["worlds"]) == 9, "nine worlds")


def noisy(raw):
    for n, case in enumerate(raw["noisy"]):
        s = case["state"]
        left = conserved(s, f"noisy {n}")
        floor = sum(abs(o[3] - total(WORLDS["W5_Composite"], o[0], o[1], o[2])) for o in s["obs"])
        check(floor == case["floor"], f"noisy {n}: floor {floor} != {case['floor']}")
        check(left == case["after"] and left <= floor + 64, f"noisy {n}: residual {left}, floor {floor}")
        check(len(s["atoms"]) == 2 and all(passes_gate(s, k) for k in range(2)), f"noisy {n}: laws")
    check(raw["noise_births"] == 0, "laws from noise")


def regimes_and_tables(raw):
    for n, step in enumerate(raw["regimes"]):
        check(conserved(step["state"], f"regime {n}") == 0, f"regime {n}: residual")
    check([(s["sheltered"], s["born"], s["woken"]) for s in raw["regimes"]] == [(0, 1, 0), (1, 1, 0), (1, 0, 1)], "shelter and wake counts")
    two, trap = raw["tables"]
    check(two["ok"] and len(two["state"]["atoms"]) == 2, "table not turned into two laws")
    check(conserved(two["state"], "table") == 0, "table residual")
    want = [3 * x - 5 if x >= 4 else -19 if -28 <= x < -4 else 0 for x in range(-32, 32)]
    check([total(two["state"]["atoms"], x, 0, 0) for x in range(-32, 32)] == want, "the two laws do not give the table back")
    check(not trap["ok"] and trap["tried"] > 0 and not trap["state"]["atoms"], "trap not rolled back")
    check(all(o[3] == o[4] for o in trap["state"]["obs"]), "trap: residual changed")


def boundaries(raw):
    names = ["SILU", "OBLIQUE_RAMP", "OBLIQUE_STRIPES", "HASH"]
    for name, case in zip(names, raw["boundaries"]):
        s = case["state"]
        left = conserved(s, name)
        check(left == case["left_l1"] and left > 0, f"{name}: residual {left}")
        check(sum(abs(o[3]) for o in s["obs"]) == case["total_l1"], f"{name}: total")
        if name == "SILU":
            check(2 * left < case["total_l1"], "SiLU: less than half explained")
        elif name == "HASH":
            check(not s["atoms"] and left == case["total_l1"], f"{name}: a law was kept")


def proposition(raw):
    p = raw["prop1"]
    g, v = p["g"], p["v"]
    m = len(g)
    q = [sum(row[d] for row in g) for d in range(len(v))]
    lhs = sum((m * row[d] - m * v[d]) ** 2 for row in g for d in range(len(v)))
    rhs = sum((m * row[d] - q[d]) ** 2 for row in g for d in range(len(v))) + m * sum((q[d] - m * v[d]) ** 2 for d in range(len(v)))
    check(lhs == rhs == p["lhs"] == p["rhs"], "proposition 1")


def dot(a, b):
    return sum(x * y for x, y in zip(a, b))


def best(score, among, k):
    return set(sorted(among, key=lambda i: (-score[i], i))[:k])


def screen(raw):
    sums = {"causal": [0] * 4, "bidir": [0] * 4}
    schedules = [0b0000, 0b1100, 0b0101, 0b1111]
    for n, case in enumerate(raw["screen"]):
        flat = case["keys"]
        keys = [flat[8 * i:8 * i + 8] for i in range(512)]
        seeds, rest = set(range(32)), set(range(32, 512))
        scores, truth, local = [], [], []
        for q_flat, w in case["heads"]:
            q = [q_flat[8 * h:8 * h + 8] for h in range(16)]
            proj = [[dot(q[h], k) for h in range(16)] for k in keys]
            score = [sum(w[h] * p[h] for h in range(16) if p[h] > 0) for p in proj]
            count = [sum(proj[i][h] > 0 for i in seeds) for h in range(16)]
            fold = [sum(w[h] * count[h] * q[h][d] for h in range(16)) for d in range(8)]
            scores.append(score)
            truth.append(best(score, range(512), 16))
            local.append(best([dot(fold, k) for k in keys], rest, 24))
        wide = best([dot(k, k) for k in keys], rest, 24)
        for s, schedule in enumerate(schedules):
            acc = seeds | wide
            causal = []
            for r in range(4):
                if schedule >> r & 1:
                    acc = acc | local[r]
                causal.append(set(acc))
            for name, pools in (("causal", causal), ("bidir", [acc] * 4)):
                hits = 0
                for r in range(4):
                    got = best(scores[r], pools[r], 16)
                    hits += len(got & truth[r])
                    tau = min(scores[r][i] for i in best(scores[r], seeds, 16))
                    pruned = best(scores[r], seeds, 16) | {i for i in pools[r] - seeds if scores[r][i] >= tau}
                    check(best(scores[r], pruned, 16) == got, f"screen {n}: pruning changed a top")
                check(hits == case[name][s], f"screen {n} {name} {s}: {hits} != {case[name][s]}")
                sums[name][s] += hits
    t = raw["screen_total"]
    check(sums["causal"] == t["causal"] and sums["bidir"] == t["bidir"], "screen totals")
    check(sums["causal"][2] - sums["causal"][1] >= 64, "interleaved does not beat late by 10 points")
    check(sums["causal"][2] > sums["causal"][0], "interleaved does not beat global only")
    check(sums["bidir"][1] >= 608, "bidirectional below 95 %")


def pairs(raw):
    """Drawn laws added together: conserved, every kept law earns its place, solved exactly where the run says so."""
    solved = {(2, False): 0, (3, False): 0, (2, True): 0}
    for n, case in enumerate(raw["pairs"]):
        s, truth, noisy = case["state"], case["truth"], case["noisy"]
        left = conserved(s, f"drawn {n}")
        noise = [abs(o[3] - total(truth, o[0], o[1], o[2])) for o in s["obs"]]
        check(max(noise) <= (52 if noisy else 0) and noisy == any(noise), f"drawn {n}: observations are not the stated laws")
        wrong = sum(total(truth, a, b, c) != total(s["atoms"], a, b, c)
                    for a in range(-16, 16) for b in range(-16, 16) for c in range(16))
        check((wrong == 0) == case["solved"], f"drawn {n}: solved is {case['solved']}, but {wrong} inputs differ")
        check(wrong != 0 or left == sum(noise), f"drawn {n}: solved, but the residual is not the noise")
        check(all(passes_gate(s, k) for k in range(len(s["atoms"]))), f"drawn {n}: a kept law does not pass the gate")
        solved[len(truth), noisy] += wrong == 0
    p = raw["pairs_solved"]
    check(solved[2, False] == p["two"][1] >= 11 and solved[3, False] == p["three"][1] >= 6, "solved counts")
    check(solved[2, True] == p["two_noisy"][1] >= 8, "solved under noise")


LARGEST = {"TINY": 1, "WIDE": 8, "BELL": 12, "RARE": 50, "OFTEN": 50, "ONE_SIDE": 52, "GROWS": 8, "BURST": 25}


def kinds(raw):
    """The same under eight other kinds of noise, which must also be what they are called."""
    solved = {k: 0 for k in LARGEST}
    for n, case in enumerate(raw["kinds"]):
        s, truth, kind = case["state"], case["truth"], case["kind"]
        left = conserved(s, f"kind {n}")
        noise = [o[3] - total(truth, o[0], o[1], o[2]) for o in s["obs"]]
        large = sum(abs(e) > 20 for e in noise)
        shape = {
            "RARE": 25 <= large <= 80 and set(map(abs, noise)) == {0, 50},
            "OFTEN": 110 <= large <= 200 and set(map(abs, noise)) == {0, 50},
            "ONE_SIDE": 60 <= large <= 145 and min(noise) == -2,
            "GROWS": all(abs(e) <= (abs(o[0]) + 1) // 2 for e, o in zip(noise, s["obs"])),
            "BURST": large > 5 and all(abs(e) <= 1 or o[2] % 4 == 1 for e, o in zip(noise, s["obs"])),
        }.get(kind, True)
        check(max(map(abs, noise)) <= LARGEST[kind] and any(noise) and shape, f"kind {n}: this is not {kind}")
        wrong = sum(total(truth, a, b, c) != total(s["atoms"], a, b, c)
                    for a in range(-16, 16) for b in range(-16, 16) for c in range(16))
        check((wrong == 0) == case["solved"], f"kind {n}: solved is {case['solved']}, but {wrong} inputs differ")
        check(wrong != 0 or left == sum(map(abs, noise)), f"kind {n}: solved, but the residual is not the noise")
        check(all(passes_gate(s, k) for k in range(len(s["atoms"]))), f"kind {n}: a kept law does not pass the gate")
        solved[kind] += wrong == 0
    check(len(raw["kinds"]) == 32 and sum(solved.values()) == raw["kinds_solved"][1] >= 18, "solved under other noise")


def snapshot(raw, data):
    body, digest = data[:-32], data[-32:]
    check(hashlib.sha256(body).digest() == digest, "snapshot digest")
    check(body[:4] == b"ACTL" and int.from_bytes(body[4:6], "little") == 1, "snapshot head")
    n = int.from_bytes(body[6:8], "little")
    check(n == raw["records"] and len(body) == 16 + 64 * n, "record count")
    root = SEED
    for i in range(n):
        words = [int.from_bytes(body[16 + 64 * i + 8 * k:24 + 64 * i + 8 * k], "little") for k in range(8)]
        h = root
        for k, w in enumerate(words):
            if k != 5:
                h = mix64(h ^ w)
        check(h == words[5] and words[4] == i + 1, f"chain breaks at record {i}")
        root = words[5]
    check(root == int.from_bytes(body[8:16], "little") and format(root, "x") == raw["chain_head"], "chain head")


def main():
    run = pathlib.Path(sys.argv[1])
    raw = json.loads((run / "act_law_run_raw.json").read_text())
    worlds(raw)
    noisy(raw)
    regimes_and_tables(raw)
    boundaries(raw)
    proposition(raw)
    pairs(raw)
    kinds(raw)
    screen(raw)
    snapshot(raw, (run / "act_law_snapshot.bin").read_bytes())
    check(raw["gates_failed"] == 0, "the run itself reports a failed gate")
    for p in problems[:20]:
        print("  " + p)
    print(f"ORACLE checks={checks} mismatches={len(problems)}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
