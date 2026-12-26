"""Checks a holotsugi-qst run without its code.

The library works on whole sheets with shifts and bit planes. Here a law is a mask of four cells and everything is counted law
by law. The legal sheets come from solving the T equations, healing from jumping ahead in the map of all 2^24 sheets, and
"any 11 lost cells come back" from a search for sets of lost cells that every law meets in none or in more than one cell. All
tournaments are drawn again from their seeds and played by all nine players, hundreds of episodes at once.
Needs numpy. Usage: python -B verify_holotsugi_qst.py RUN_DIR [quick]"""
import concurrent.futures, itertools, json, math, pathlib, sys
import numpy as np

M64 = 2 ** 64 - 1
U32, U64 = np.uint32, np.uint64
MAGIC, FILE_MAGIC, VERSION = 0x51514F48, int.from_bytes(b"!HOLAQ01"[::-1], "big"), 1
SEED = 0x4A5100000000
TICKS, EPISODES = 200, 100
DWELLS, DRIFTS = (20, 50, 200), ((5, 35), (35, 5), (10, 30), (30, 10))
PLAYERS = "BODY NEAR LATEST COPIES_LATEST COPIES PACKED FIRM QST_V3 ALL".split()
ok, bad = 0, []


def check(good, what):
    global ok
    ok += 1
    if not good: bad.append(what)


# ---- the law, by solving equations ----
def cell(x, y): return x % 8 + 8 * (y % 4)
def law(shape, x, y):
    m = 0
    for a, b in shape: m ^= 1 << cell(x + a, y + b)
    return m
def orbit(shape): return {law(shape, x, y) for x in range(8) for y in range(4)}

SHAPES = [(-1, 0), (0, 0), (1, 0), (0, 1)], [(-3, 0), (-1, 2), (0, 0), (0, 1)], [(-3, 1), (0, 0), (0, 3), (3, 1)], [(-4, 2), (-2, 3), (0, 0), (2, 1)]
T = orbit(SHAPES[0])
KIN = sorted(set().union(*map(orbit, SHAPES)))
NEAR = sorted(T)
# Laws of a damaged sheet can disagree about a lost cell. Then the first one is believed, shape by shape, seat by seat.
ASKED = [[law(shape, c % 8 - a, c // 8 - b) for shape in SHAPES for a, b in shape] for c in range(32)]


def solutions(equations):
    pivots = {}
    for e in equations: # leading cell highest, so that the first row stays free
        while e and e.bit_length() - 1 in pivots: e ^= pivots[e.bit_length() - 1]
        if e: pivots[e.bit_length() - 1] = e
    free = [c for c in range(32) if c not in pivots]
    out = {}
    for byte in range(1 << len(free)):
        w = sum((byte >> i & 1) << c for i, c in enumerate(free))
        for c in sorted(pivots):
            if (w & pivots[c] & ~(1 << c)).bit_count() & 1: w |= 1 << c
        out[byte] = w
    return free, out


free, sheets = solutions(T)
WORD = np.array([sheets[b] for b in range(256)], U32)
GRAY = np.arange(256) ^ np.arange(256) >> 1

NEED = np.array([min(64, int(14 / math.log((1 - p) / p))) for p in (min(max((i + .5) / 128, .004), .497) for i in range(65))])


# ---- rules, law by law ----
def counts(w, laws):
    """broken laws around every cell: array of shape w.shape + (32,)"""
    masks = np.array(laws, U32)
    broken = (np.bitwise_count(w[..., None] & masks) & 1).astype(np.float32)
    return (broken @ MEMBER[len(laws)]).astype(np.int8)
MEMBER = {len(l): np.array([[m >> c & 1 for c in range(32)] for m in l], np.float32) for l in (KIN, NEAR)}
BITS = (1 << np.arange(32, dtype=U64)).astype(U32)
def signs(w): return (w[..., None] & BITS) != 0
def pack(b): return (b * BITS).sum(-1, dtype=U32)


def see(body, sight, near=False):
    p, q = (counts(x, NEAR if near else KIN) for x in (body, sight))
    follow = (q == 0) | (p >= 2) & (q <= p) if near else q <= np.maximum(p, 4 - p)
    return body ^ pack(follow & signs(body ^ sight))
def rest(body, near=False): return body ^ pack(2 * counts(body, NEAR if near else KIN) > (4 if near else 13))


def misses(sheet): return np.bitwise_count(sheet[..., None] ^ WORD).astype(np.int16)
def resemblance(m):
    best = m.min(-1)
    return np.where((m == best[..., None]).sum(-1) == 1, m.argmin(-1), 256), best
def first_in_gray(m): return GRAY[m[..., GRAY].argmin(-1)]


# ---- random numbers and chains ----
def splitmix(state):
    z = state.astype(U64)
    z = (z ^ z >> U64(30)) * U64(0xBF58476D1CE4E5B9)
    z = (z ^ z >> U64(27)) * U64(0x94D049BB133111EB)
    return z ^ z >> U64(31)
def below(z, n): # high half of a 64 x 32 bit product
    n = U64(n)
    return (z >> U64(32)) * n + ((z & U64(0xFFFFFFFF)) * n >> U64(32)) >> U64(32)
def mix(h, w):
    t = (h ^ w) * 0x9E3779B97F4A7C15 & M64
    t = (t ^ t >> 32) * 0xD6E8FEB86659FD93 & M64
    t ^= t >> 29
    return ((t << 23 | t >> 41) + 0x632BE59BD9B4E019) & M64


def streams(seed, pct, late, dwell):
    """the bytes and the wrong signs of all episodes of one tournament"""
    changes = np.arange(TICKS) // dwell
    per_episode = TICKS * 32 + changes[-1] + 1
    first = np.arange(EPISODES)[:, None] * per_episode + np.arange(TICKS) * 32 + changes + 1 # draws before the signs of a tick
    def draw(i): return splitmix(U64(seed) + (i + 1).astype(U64) * U64(0x9E3779B97F4A7C15))
    step = np.where(np.arange(TICKS) % dwell == 0, 1 + below(draw(first - 1), 255).astype(int), 0)
    level = np.where(np.arange(TICKS) < TICKS // 2, pct, late)
    wrong = below(draw(first[..., None] + np.arange(32)), 100).astype(int) < level[:, None]
    return np.bitwise_xor.accumulate(step, 1), pack(wrong)


def tracker(answer, level):
    return {"answer": answer.copy(), "level": np.full(len(answer), level), "e": 0}
def follow_all(s, m, unit, window, cap, order):
    """the rule of QST-V3 for every guess, from the misses m of every guess; the leader is the first one in `order`"""
    lane = np.arange(len(m))
    own = m[lane, s["answer"]].astype(int)
    gap = own * unit - s["level"]
    s["level"] = s["level"] + (gap >> 3 if window == 8 else np.sign(gap) * (abs(gap) // window))
    e = np.maximum(0, s["e"] + 2 * (own[:, None] - m))
    top = e.max(1)
    need = np.minimum(NEED[np.minimum(s["level"] >> 9, 64)], cap)
    change = top > need
    over = np.where(change, top - need, 0)
    leader = order[e[:, order].argmax(1)]
    e = np.maximum(0, e - over[:, None])
    e[lane[change], s["answer"][change]] = np.maximum(0, need - over)[change]
    e[lane[change], leader[change]] = 0
    s["answer"], s["e"] = np.where(change, leader, s["answer"]), e


WALSH = np.array([sum(((g & i).bit_count() & 1) << i for i in range(16)) for g in range(16)], U32)


def play(config):
    byte, wrong = streams(*config)
    score = np.zeros((9, EPISODES), int)
    lane = np.arange(EPISODES)
    for t in range(TICKS):
        truth = byte[:, t]
        s, c = WORD[truth] ^ wrong[:, t], truth.astype(U32) * U32(0x01010101) ^ wrong[:, t]
        m = misses(s)
        halves = [np.bitwise_count((WALSH[truth >> 4 * i & 15] ^ wrong[:, t] >> U32(16 * i) & U32(65535))[:, None] ^ WALSH).astype(int) for i in (0, 1)]
        seen = first_in_gray(m)
        if t == 0:
            body = near = firm = s
            sure = np.zeros((EPISODES, 32), bool)
            copies = c
            answer, rival, evidence, level = seen, seen, np.zeros(EPISODES, int), np.full(EPISODES, 38)
            every = tracker(seen, 9830)
            v3 = [tracker(h.argmin(1), 9830) for h in halves]
            age = 1
        else:
            body, near = see(body, s), see(near, s, True)
            # four copies
            b, o = signs(copies).reshape(-1, 4, 8), signs(c).reshape(-1, 4, 8)
            p, q = ((x[:, :, None] != x[:, None]).sum(2) for x in (b, o))
            flip = 0x06B18C2040008 >> (((b != o) * 5 + p) * 5 + q).astype(np.int64) & 1
            copies = copies ^ pack(flip.reshape(-1, 32).astype(bool))
            # answer, challenger, evidence, level
            own = m[lane, answer].astype(int)
            level = np.clip(level + (own * 8 - level + 32 >> 6), 0, 255)
            evidence = np.where(rival != answer, np.maximum(0, evidence + 2 * (own - m[lane, rival])), 0)
            gain = 2 * (own - m[lane, seen])
            rival, evidence = np.where(gain > evidence, seen, rival), np.maximum(gain, evidence)
            need = NEED[np.minimum(level // 2, 64)] * 7 // 4
            change = evidence > need
            answer, rival = np.where(change, rival, answer), np.where(change, answer, rival)
            evidence = np.minimum(np.where(change, np.maximum(0, 2 * need - evidence), evidence), 255)
            # cells that can be sure
            p, q, d = counts(firm, KIN), counts(s, KIN), signs(firm ^ s)
            turn = d & (q + 5 * sure <= np.where(p == 0, 7, p + 1))
            sure = np.where(~turn & (q <= 8), ~d, sure)
            firm = firm ^ pack(turn)
            follow_all(every, m, 2048, 8, 64, GRAY)
            age += age < 24
            for x, h in zip(v3, halves): follow_all(x, h, 4096, min(age + 3, 24) if age < 24 else 24, 40, np.arange(16))
        votes = signs(copies).reshape(-1, 4, 8).sum(1), signs(c).reshape(-1, 4, 8).sum(1)
        got = [resemblance(misses(body))[0], resemblance(misses(near))[0], resemblance(m)[0],
               *(np.where((v == 2).any(1), 256, ((v > 2) << np.arange(8)).sum(1)) for v in votes[::-1]),
               answer, resemblance(misses(firm))[0], v3[0]["answer"] | v3[1]["answer"] << 4, every["answer"]]
        for i, g in enumerate(got): score[i] += g == truth
    return score


def clearly(a, b):
    d = a - b
    return d.sum() > 0 and int(d.sum()) ** 2 > 9 * int((d * d).sum())
def clear(s): return [sum(1 << j for j in range(9) if clearly(s[i], s[j])) for i in range(9)]


def rest_ends(near):
    """all sheets with an empty first row: where they end, by distance to the nearest legal sheet"""
    n = 1 << 24
    jump, turned = np.empty(n, U32), np.empty(n, np.uint8) # the next sheet, again with an empty first row, and the byte taken out
    dist, byte = np.empty(n, np.uint8), np.empty(n, np.uint16)
    def part(i):
        a = np.arange(i, i + (1 << 14), dtype=U32)
        w = rest(a << U32(8), near)
        turned[a] = w & U32(255)
        jump[a] = (w ^ WORD[w & U32(255)]) >> U32(8)
        byte[a], dist[a] = resemblance(misses(a << U32(8)))
    with concurrent.futures.ThreadPoolExecutor(8) as pool: list(pool.map(part, range(0, n, 1 << 14)))
    fixed = (jump == np.arange(n, dtype=U32)) & (turned == 0)
    moving_in_place = (jump == np.arange(n, dtype=U32)) & (turned != 0) # comes back as the sheet plus a legal one: never settles
    for _ in range(12): # 4096 beats
        turned = turned ^ turned[jump]
        jump = jump[jump]
    settled = fixed[jump]
    legal = settled & (jump == 0)
    kinds = {"home": legal & (byte == turned), "other": legal & (byte < 256) & (byte != turned), "chose_among_several": legal & (byte == 256),
             "stuck": settled & ~legal, "restless": ~settled}
    return dist, {k: np.bincount(dist[v], minlength=16).tolist() for k, v in kinds.items()}, int(moving_in_place.sum())


def smallest_stubborn(laws, limit):
    """sizes of the sets of lost cells with cell 0, up to `limit`, that no law helps: every law meets them in none or in several"""
    found, seen, todo = {}, set(), [1]
    while todo:
        s = todo.pop()
        open_ = [m for m in laws if (m & s).bit_count() == 1]
        if not open_: found.setdefault(s.bit_count(), set()).add(s); continue
        if s.bit_count() == limit: continue
        for c in range(32):
            if open_[0] >> c & 1 and not s >> c & 1 and s | 1 << c not in seen: seen.add(s | 1 << c); todo.append(s | 1 << c)
    return found


def main():
    run = json.loads((pathlib.Path(sys.argv[1]) / "holotsugi_qst_run_raw.json").read_text())
    quick = len(sys.argv) > 2
    facts = run["facts"]
    check(all(g["failures"] == 0 and g["checks"] > 0 for g in run["gates"]) and len(run["gates"]) == 8, "a gate failed")

    check(free == list(range(8)) and len(sheets) == 256, "the first row is not the free byte")
    check(len(KIN) == 104 and len(NEAR) == 32 and all((w & m).bit_count() % 2 == 0 for w in sheets.values() for m in KIN), "laws")
    check([sum(m >> c & 1 for m in KIN) for c in range(32)] == [13] * 32, "13 laws a cell")
    check(np.bincount(np.bitwise_count(WORD), minlength=33).tolist() == facts["sheets_by_filled_cells"], "weights")
    column = [sum((sheets[1 << b] >> c & 1) << b for b in range(8)) for c in range(32)]
    four = [q for q in itertools.combinations(range(32), 4) if column[q[0]] ^ column[q[1]] ^ column[q[2]] ^ column[q[3]] == 0]
    check([len(four), sum(0 in q for q in four)] == facts["laws_of_four_cells"], "280 laws")
    check(NEED.tolist() == facts["threshold_by_noise"], "threshold table")
    check(facts["bytes_kept_by_player"] == [4, 4, 0, 0, 4, 4, 8, 176, 520], "bytes kept")

    check(facts["regrow_tried_by_lost_cells"] == [0] + [math.comb(31, n - 1) for n in range(1, 12)] == facts["regrow_complete_by_lost_cells"], "sets of lost cells")
    stubborn = smallest_stubborn(KIN, 11)
    check(not stubborn, f"some lost cells cannot come back: {[(n, len(s)) for n, s in stubborn.items()]}")

    # the life of 400 steps
    flat = facts["trace_act_input_body_still_answer"]
    body, root = 0, mix(FILE_MAGIC, VERSION)
    for t in range(400):
        act, x, new, still, answer = flat[5 * t:5 * t + 5]
        old, left, status = body, 0, 0
        if x > {2: 0, 3: 255}.get(act, 2 ** 32 - 1): status = 2
        elif act == 0: body = x
        elif act == 1: body = int(see(np.array([body], U32), np.array([x], U32))[0])
        elif act == 2: body = int(rest(np.array([body], U32))[0])
        elif act == 3: body ^= sheets[x]
        else:
            body, left = body & ~x, x
            while left: # one beat: every lost cell that some law can tell
                tell = {}
                for c in range(32):
                    if left >> c & 1:
                        for m in ASKED[c]:
                            if m & left == 1 << c: tell.setdefault(1 << c, (body & m).bit_count() & 1)
                if not tell: break
                for c, v in tell.items(): body |= c * v; left &= ~c
            status = int(left != 0)
        near, d = resemblance(misses(np.array([body], U32)))
        check((body, left, int(near[0])) == (new, still, answer), f"step {t}")
        for word in (x, body | left << 32, int(near[0]), int(d[0]), (old ^ body).bit_count(), t + 1, act | status << 8 | MAGIC << 32): root = mix(root, word)
    check([root >> 32, root & 0xFFFFFFFF] == facts["trace_root_high_low"], "root of the life")

    # tournaments
    configs = {f"score_dwell_{w}_noise_{5 * l}": (SEED | d << 16 | l << 8, 5 * l, 5 * l, w) for d, w in enumerate(DWELLS) for l in range(10)}
    drifts = {f"score_dwell_{w}_noise_{a}_then_{b}": (SEED | 1 << 24 | d << 16 | l << 8, a, b, w) for d, w in enumerate(DWELLS) for l, (a, b) in enumerate(DRIFTS)}
    todo = {**configs, **drifts}
    if quick: todo = {k: v for k, v in todo.items() if k in ("score_dwell_20_noise_20", "score_dwell_50_noise_30", "score_dwell_200_noise_40", "score_dwell_50_noise_5_then_35")}
    with concurrent.futures.ProcessPoolExecutor(8) as pool: scores = dict(zip(todo, pool.map(play, todo.values())))
    for name, s in scores.items(): check(s.sum(1).tolist() == facts[name], f"{name}: {s.sum(1).tolist()} not {facts[name]}")
    if not quick:
        overall = 0
        for w in DWELLS:
            s = sum(scores[f"score_dwell_{w}_noise_{5 * l}"] for l in range(10))
            check(clear(s) == facts[f"clear_dwell_{w}"], "who is clearly better")
            overall = overall + s
        changing = sum(scores[k] for k in drifts)
        for name, s in (("overall", overall), ("overall_changing_noise", changing)):
            check(s.sum(1).tolist() == facts["score_" + name] and clear(s) == facts["clear_" + name], name)
        for near in (False, True):
            name = "rest_near" if near else "rest_kin"
            dist, kinds, _ = rest_ends(near)
            check(np.bincount(dist, minlength=16).tolist() == facts[name + "_sheets_by_distance"], name + " distances")
            for k, v in kinds.items(): check(v == facts[f"{name}_{k}"], f"{name} {k}")
        twelve = smallest_stubborn(KIN, 12)
        legal = {w for w in sheets.values() if w & 1 and w.bit_count() == 12}
        print(f"LOST_SETS_OF_12_THAT_STAY={len(twelve.get(12, ()))} OF_WHICH_LEGAL_SHEETS={len(twelve.get(12, set()) & legal)} (with cell 0, of {math.comb(31, 11)})")
    print(f"PYTHON_CHECKS={ok} MISMATCHES={len(bad)}{' QUICK' if quick else ''}")
    for b in bad[:20]: print("  ", b)
    return 1 if bad else 0


if __name__ == "__main__": sys.exit(main())
