#!/usr/bin/env python3
"""Breaks one thing at a time in a copy of the library. The unit tests or the gates must notice every time, and the
unchanged copy must pass.

usage: mutations.py WORKFOLDER"""
import shutil
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

PKG = Path(__file__).resolve().parents[1]

# file, old text, new text
MUTATIONS = {
    "certificate: negative slack accepted": ("witness_oracle", "&h) < u[i] {", "&h) < u[i] - 99 {"),
    "certificate: a column used twice accepted": ("witness_oracle", "seen & bit(j) != 0 || forbidden[i] & bit(j) != 0 { return {} }", "forbidden[i] & bit(j) != 0 { return {} }"),
    "certificate: a forbidden edge accepted": ("witness_oracle", "seen & bit(j) != 0 || forbidden[i] & bit(j) != 0 { return {} }", "seen & bit(j) != 0 { return {} }"),
    "certificate: dual sum not compared": ("witness_oracle", "if total != dual || total != i128(i64(total))", "if total != i128(i64(total))"),
    "certificate: tight edges missed": ("witness_oracle", "places_of(h[:n], u[i]) &~", "places_of(h[:n >> 1], u[i]) &~"),
    "certificate: forbidden columns count as tight": ("witness_oracle", "&~ forbidden[i] &~ bit(int(a[i]))", "&~ bit(int(a[i]))"),
    "certificate: huge duals accepted": ("witness_oracle", "if u64(v[i] + i64(SAFE)) > 2 * SAFE { return {} }", ""),
    "components: link to an open vertex ignored": ("witness_oracle", "low[i] = min(low[i], index[k])", "low[i] = min(low[i], low[i])"),
    "components: closed vertices still count": ("witness_oracle", "open &~= group", "open |= group"),
    "components: low not handed up": ("witness_oracle", "low[up] = min(low[up], low[i])", "low[up] = min(low[up], index[i])"),
    "second optimum: cycle left open": ("witness_oracle", "			out[r] = a[to]\n", ""),
    "exact duals: one round": ("witness_oracle", "for _ in 0..=n {", "for _ in 0..=1 {"),
    "hall: matching not grown": ("witness_oracle", "if end := fresh &~ taken; end != 0 {", "if end := fresh &~ taken; end != 0 && head == 0 {"),
    "hall: rows reached are left out": ("witness_oracle", "			left |= i\n", ""),
    "hall: only the first stranded row": ("witness_oracle", "	left = all &~ placed\n", "	left = all &~ placed\n	left &= -left\n"),
    "hall check: equal sizes pass": ("witness_oracle", "count(right) < count(left)", "count(right) <= count(left)"),
    "bellman-ford: backward edges ignored": ("witness_oracle", "if amount[i * k + j] > 0 && sink[j] - c < source[i]", "if amount[i * k + j] > 1 << 60 && sink[j] - c < source[i]"),
    "lapjv: transfer takes too much": ("lapjv", "s.prices[s.row_assign[i]] -= t.second }", "s.prices[s.row_assign[i]] -= t.second + 1 }"),
    "lapjv: a column asks the wrong row": ("lapjv", "s.prices[j], cheapest[j] = h, u8(i) }", "s.prices[j] = h }"),
    "lapjv: row reduction lowers too far": ("lapjv", "s.prices[j] -= t.second - t.best", "s.prices[j] -= t.second - t.best + 1"),
    "lapjv: the displaced row is lost": ("lapjv", "				free[count] = before\n				count += 1\n", ""),
    "paths: first free column taken": ("lapjv", "if d == near && i != root", "if i != root"),
    "paths: duals not updated": ("lapjv", "s.prices[j] += dist[j] - near", "s.prices[j] += 0 * (dist[j] - near)"),
    "paths: base of a scanned row wrong": ("lapjv", "- s.prices[at] - near\n", "- s.prices[at]\n"),
    "duals not normalized": ("lapjv", "for &p in s.prices[:s.n] { p -= low }", "for &p in s.prices[:s.n] { p -= 0 * low }"),
    "a refusal still commits": ("lapjv", "	n := int(t.n)\n	a, f :=", "	n := int(t.n)\n	s^ = t^\n	a, f :="),
    "partner named despite a tie": ("lapjv", "if !s.solved || s.ambiguous & bit(row) != 0 {", "if !s.solved {"),
    "warm start: every row kept": ("current_rent", "if h[at] != low ||", "if h[at] > low + 1000 ||"),
    "warm start: a lost edge is kept": ("current_rent", " || s.forbidden_mask[i] & bit(at) != 0 {", " {"),
    "warm start: auction prices taken as they are": ("current_rent", "p = -(p >> s.price_shift)", "p = p >> s.price_shift"),
    "warm start: no limit on broken rows": ("current_rent", "(n - n >> 2 if max_free == THREE_QUARTER else max_free)", "(n if max_free == THREE_QUARTER else max_free)"),
    "repair: debt ignored": ("current_rent", "if debt[i] > eps {", "if debt[i] > 8 * eps + 4096 {"),
    "repair: shock not noticed": ("current_rent", "if w.free <= policy.max_invalid && all <= policy.max_debt << k {", "if w.free <= MAX_N {"),
    "repair: lost edge costs nothing": ("current_rent", "else i64(1) << 60", "else 0"),
    "auction: ends at eps 8": ("auction", "if eps == 1 { break }", "if eps <= 8 { break }"),
    "auction: rows over eps are kept": ("auction", "> o.best + eps {", "> o.best + 8 * eps {"),
    "auction: bid too high": ("auction", "o.second - o.best if", "2 * (o.second - o.best) if"),
    "auction: costs not scaled enough": ("auction", "	k := bit_length(n)\n	t.prices", "	k := bit_length(n) >> 1\n	t.prices"),
    "auction: ties not seen in full rows": ("auction", "return {best, best, tied} }", "return {best, best + 4096, tied} }"),
    "auction: overflow not refused": ("auction", "i128(4 * n + 4) * (max_abs_cost", "i128(4) * (max_abs_cost"),
    "auction: budget not kept": ("auction", "		if w.augs >= budget { return false }\n		w.augs += 1\n		i := int(queue", "		w.augs += 1\n		i := int(queue"),
    "auction: ties not spread": ("auction", "above := m &~ low_mask(i)", "above := m &~ low_mask(0)"),
    "auction: the winner pays more than the bid": ("auction", "s.prices[j] = offer[j]", "s.prices[j] = offer[j] + 2 * eps"),
    "partial: any row may use any way out": ("partial", "(low_mask(n) &~ low_mask(k) &~ bit(k + i))", "(0 & bit(k + i))"),
    "partial: creation is free": ("partial", "= create[j]", "= 0 * create[j]"),
    "partial: created columns not cleared": ("partial", "			out.created &~= bit(j)\n", ""),
    "flow: sink duals not updated": ("estuary", "-= near - dist[lowest(s)]", "-= 0 * (near - dist[lowest(s)])"),
    "flow: source duals not updated": ("estuary", "+= near - when_reached[lowest(s)]", "+= 0 * (near - when_reached[lowest(s)])"),
    "flow certificate: a costly edge accepted": ("estuary", "(x > 0 && slack != 0)", "(x > 0 && slack < 0)"),
    "flow: overflow not refused": ("estuary", "sent * max(top, 1) >", "sent * min(top, 1) >"),
    "flow: exchange through the source itself": ("estuary", "sinks, sources := bit(start), bit(i)", "sinks, sources := bit(start), u64(0)"),
    "flow: second optimum missed": ("estuary", "					todo |= fresh\n", ""),
    "tree: update stops a level early": ("tree_transport", "if x & mask == y & mask { break }", "if x & (mask >> 1) == y & (mask >> 1) { break }"),
    "tree: demand moves like supply": ("tree_transport", "d := mass if side == .SUPPLY else -mass", "d := mass"),
    "tree: more than there is may move": ("tree_transport", " || mass > held[x] {", " {"),
    "plan: list order lost": ("tree_transport", "				a.last = b.last\n", ""),
    "plan: cost to the root": ("tree_transport", "- 2 * t.up[half + p])", "- t.up[half + p])"),
    "chain: work counters left out": ("types", "[7]int{0, 1, 2, 3, 4, 6, 7}", "[7]int{0, 1, 2, 3, 4, 4, 7}"),
    "no change (control)": None,
}


def run(*args, cwd, limit=None):
    return subprocess.run([str(a) for a in args], capture_output=True, text=True, encoding="utf-8", errors="replace", cwd=cwd, timeout=limit)


def go(job):
    i, (name, change) = job
    root = Path(sys.argv[1]) / f"m{i}"
    shutil.rmtree(root, ignore_errors=True)
    for part in ("src", "gates"):
        shutil.copytree(PKG / part, root / part)
    if change:
        path = root / "src" / f"{change[0]}.odin"
        text = path.read_text(encoding="utf-8")
        if text.count(change[1]) != 1:
            return name, f"TEXT FOUND {text.count(change[1])} TIMES", False
        path.write_text(text.replace(change[1], change[2]), encoding="utf-8", newline="\n")
    for part in ("src", "gates"):  # the unit tests are quick and catch many
        exe = root / f"{part}.exe"
        r = run("odin", "build", root / part, "-build-mode:test", "-vet-nil-deref", "-vet-uninitialized", f"-out:{exe}", cwd=root)
        if r.returncode != 0:
            return name, "DOES NOT BUILD " + r.stderr[-300:], False
        try:
            if run(exe, cwd=root, limit=20).returncode != 0:  # started directly, so that a program that hangs can be stopped
                return name, f"caught by {part}", change is not None
        except subprocess.TimeoutExpired:
            return name, "HANGS", False
    return name, "NOT CAUGHT" if change else "passes", change is None


with ThreadPoolExecutor(4) as pool:
    results = list(pool.map(go, enumerate(MUTATIONS.items())))
for name, how, _ in results:
    print(f"{how:<16} {name}")
control = results[-1][2]
caught = sum(how.startswith("caught") for _, how, _ in results[:-1])
print(f"FERRYMAN_MUTATIONS tried={len(results) - 1} caught={caught} control_passes={control}")
sys.exit(0 if control and caught == len(results) - 1 else 1)
