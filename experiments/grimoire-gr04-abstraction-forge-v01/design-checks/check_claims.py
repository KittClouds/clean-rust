"""GR-04 design checks. Small exact checks of the claims the design relies on.

Run: python -I check_claims.py   (standard library only, deterministic)

These are design checks on a toy model, not experimental results. Programs are conjunctions of
atoms, which is enough to exercise K0's flatten / sort / deduplicate normalisation.
"""

import itertools
import json
import math
import random

TAG = 4  # bits for a node tag (11 node kinds, fixed width)


def width(n):
    return 0 if n <= 1 else math.ceil(math.log2(n))


def gamma(n):
    """Elias gamma code length for n >= 1."""
    return 2 * int(math.log2(n)) + 1


# ---------------------------------------------------------------- 1. sharing patterns
def set_partitions(items):
    if not items:
        yield []
        return
    head, rest = items[0], items[1:]
    for part in set_partitions(rest):
        yield [[head]] + part
        for i in range(len(part)):
            yield part[:i] + [[head] + part[i]] + part[i + 1:]


def bell(n):
    return sum(1 for _ in set_partitions(list(range(n))))


def patterns_for_constant_column(k):
    """Enumerate every (keep-constant | parameter-sharing) pattern for k positions with one constant."""
    seen = set()
    for labels in itertools.product(range(k + 1), repeat=k):  # 0 = stays constant
        canon, names = [], {}
        for x in labels:
            canon.append(0 if x == 0 else names.setdefault(x, len(names) + 1))
        seen.add(tuple(canon))
    return len(seen)


def min_parameters(columns):
    """Fewest parameters for non-constant columns under one fixed alignment, by exhaustion."""
    pos = [i for i, c in enumerate(columns) if len(set(c)) > 1]
    best = None
    for part in set_partitions(pos):
        if all(len({columns[i] for i in block}) == 1 for block in part):
            best = len(part) if best is None else min(best, len(part))
    return best or 0


def check_sharing():
    counts = {k: (patterns_for_constant_column(k), bell(k + 1)) for k in range(1, 6)}
    assert all(a == b for a, b in counts.values())
    rng = random.Random(1)
    trials = 300
    for _ in range(trials):
        cols = [tuple(rng.choice("ab") for _ in range(3)) for _ in range(5)]
        want = len({c for c in cols if len(set(c)) > 1})
        assert min_parameters(cols) == want
    return {"constant_column_patterns_k1_to_5": [counts[k][0] for k in counts],
            "equals_bell_k_plus_1": True, "min_grouping_equals_distinct_columns_trials": trials}


# ---------------------------------------------------------------- 2. rewriting and selection
N_PRED, N_ENT = 4, 8


def atom_bits():
    return TAG + width(N_PRED) + 2 * (2 + width(N_ENT))


def conj_bits(n_items, item_bits):
    if n_items == 1:
        return item_bits
    return TAG + gamma(n_items - 1) + item_bits * n_items


def rewrite_bits(program, library, allow_overlap):
    """Cheapest way to write a conjunction of ground atoms with zero-parameter definitions.

    Overlapping covers are legal because K0 deduplicates operands after expansion."""
    atoms = sorted(program)
    n = len(atoms)
    full = (1 << n) - 1
    index = {a: i for i, a in enumerate(atoms)}
    pieces = [(1 << i, atom_bits()) for i in range(n)]
    app = TAG + width(len(library))
    for d in library:
        if d <= program:
            mask = 0
            for a in d:
                mask |= 1 << index[a]
            pieces.append((mask, app))
    # best[mask][k] = fewest bits of operands using k operands that cover exactly mask
    best = [dict() for _ in range(full + 1)]
    best[0][0] = 0
    for mask in range(full + 1):
        for k, bits in best[mask].items():
            for piece, cost in pieces:
                if not allow_overlap and mask & piece:
                    continue
                new = mask | piece
                if new == mask:
                    continue
                v = bits + cost
                if v < best[new].get(k + 1, 1 << 30):
                    best[new][k + 1] = v
    return min(v if k == 1 else TAG + gamma(k - 1) + v for k, v in best[full].items())


def library_bits(library):
    return gamma(len(library) + 1) + sum(conj_bits(len(d), atom_bits()) for d in library)


def total_bits(programs, library, allow_overlap=True):
    return library_bits(library) + sum(rewrite_bits(p, library, allow_overlap) for p in programs)


def candidates(programs):
    out = set()
    for a, b in itertools.combinations(programs, 2):
        c = frozenset(a & b)
        if len(c) >= 2:
            out.add(c)
    frontier = set(out)
    while frontier:
        new = {frozenset(x & p) for x in frontier for p in programs} - out
        frontier = {c for c in new if len(c) >= 2}
        out |= frontier
    return sorted(out, key=lambda s: (len(s), sorted(s)))


def greedy(programs, cands, k):
    lib = []
    while len(lib) < k:
        scored = [(total_bits(programs, lib + [c]), i) for i, c in enumerate(cands) if c not in lib]
        if not scored or min(scored)[0] >= total_bits(programs, lib):
            break
        lib.append(cands[min(scored)[1]])
    return lib


def optimum(programs, cands, k):
    best = (total_bits(programs, []), [])
    for r in range(1, k + 1):
        for lib in itertools.combinations(cands, r):
            v = total_bits(programs, list(lib))
            if v < best[0]:
                best = (v, list(lib))
    return best


def check_greedy():
    rng = random.Random(7)
    found = None
    tried = 0
    for _ in range(4000):
        programs = [frozenset(rng.sample(range(8), rng.randint(3, 6))) for _ in range(5)]
        cands = candidates(programs)
        if not 3 <= len(cands) <= 18:
            continue
        tried += 1
        g = total_bits(programs, greedy(programs, cands, 2))
        o, lib = optimum(programs, cands, 2)
        if g > o and (found is None or g - o > found["gap_bits"]):
            found = {"gap_bits": g - o, "greedy_bits": g, "optimum_bits": o,
                     "programs": [sorted(p) for p in programs],
                     "optimum_library": [sorted(d) for d in lib]}
        if tried >= 400:
            break
    assert found, "no greedy counterexample found"
    found["instances_searched"] = tried
    return found


def check_overlap():
    program = frozenset(range(6))
    lib = [frozenset({0, 1, 2, 3}), frozenset({2, 3, 4, 5})]
    over = rewrite_bits(program, lib, True)
    disjoint = rewrite_bits(program, lib, False)
    assert over < disjoint
    return {"overlapping_cover_bits": over, "disjoint_cover_bits": disjoint}


# ---------------------------------------------------------------- 3. compression against search
def check_search_cost():
    """Candidates no longer than one plain atom, when m two-parameter definitions are retained."""
    atoms = N_PRED * N_ENT ** 2
    rows = []
    for m in (0, 1, 2, 4, 8):
        app_bits = TAG + width(m) + 2 * (2 + width(N_ENT))
        shorter = m * N_ENT ** 2 if app_bits < atom_bits() else 0
        tied = m * N_ENT ** 2 if app_bits == atom_bits() else 0
        rows.append({"definitions": m, "application_bits": app_bits, "atom_bits": atom_bits(),
                     "candidates_before_atoms": shorter, "candidates_tied_with_atoms": tied,
                     "atom_candidates": atoms,
                     "expected_rank_of_an_atom_target": shorter + (atoms + tied + 1) / 2})
    return rows


# ---------------------------------------------------------------- 4. lifting a constant
def check_lifting():
    """Under description length, when does turning a constant column into a parameter pay?"""
    const_bits, param_bits, type_bits = 2 + width(N_ENT), 2, 3
    rows = []
    for k in (1, 2, 4, 6):
        for uses in (2, 4):
            saving = k * (const_bits - param_bits)
            cost = uses * const_bits + type_bits
            rows.append({"occurrences_in_body": k, "uses": uses, "lifting_pays": saving > cost})
    return rows


# ---------------------------------------------------------------- 5. acyclic expansion
def check_expansion():
    """d_k(x) = (forall $v D (and d_{k-1}($v) (not d_{k-1}(x)))); size of the K0 expansion."""
    size = 1
    out = []
    for level in range(1, 13):
        size = 2 * size + 3
        out.append(size)
    return {"expanded_nodes_by_level": out, "first_level_over_4096": next(i for i, s in enumerate(out, 1) if s > 4096)}


# ---------------------------------------------------------------- 6. recheck of mathematics pass I
def pass_one_ranks(m, pairs):
    """Number of candidates at each size when `pairs` disjoint pair macros are retained.

    Atoms outside a macro give (1+z); each macro pair gives (1+3z): either atom or the macro."""
    poly = [1]
    for factor, times in (([1, 3], pairs), ([1, 1], m - 2 * pairs)):
        for _ in range(times):
            out = [0] * (len(poly) + 1)
            for i, c in enumerate(poly):
                out[i] += c * factor[0]
                out[i + 1] += c * factor[1]
            poly = out
    return lambda size: sum(poly[1:size]) + (poly[size] + 1) / 2


def check_pass_one():
    m, s = 16, 4
    base = pass_one_ranks(m, 0)(s)
    single = pass_one_ranks(m, 1)
    used, unused = single(s - 1), single(s)
    critical = (unused - base) / (unused - used)
    uniform_p = math.comb(m - 2, s - 2) / math.comb(m, s)
    stationary = (uniform_p * used + (1 - uniform_p) * unused) / base - 1
    double = pass_one_ranks(m, 2)
    pair_cost = lambda q: q * double(s - 2) + 2 * (0.25 - q) * double(s - 1) + (1 - 0.5 + q) * double(s)
    saving, loss = base - used, unused - base
    return {"baseline": base, "macro_used": used, "macro_unused": unused,
            "critical_reuse_probability": critical,
            "uniform_targets_reuse_probability": uniform_p,
            "uniform_targets_enumeration_change_percent": round(100 * stationary, 2),
            "two_macros_at_q0": pair_cost(0.0), "two_macros_slope_in_q": pair_cost(1.0) - pair_cost(0.0),
            "one_macro_at_marginal_quarter": 0.25 * used + 0.75 * unused,
            "selective_recruitment_value": 0.5 * saving - 0.5 * loss,
            "value_when_perfectly_informed": 0.5 * saving}


if __name__ == "__main__":
    print(json.dumps({
        "sharing": check_sharing(),
        "greedy_not_optimal": check_greedy(),
        "overlapping_replacement": check_overlap(),
        "compression_against_search": check_search_cost(),
        "lifting_a_constant": check_lifting(),
        "acyclic_expansion": check_expansion(),
        "mathematics_pass_one": check_pass_one(),
    }, indent=2))
