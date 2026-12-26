"""The reference script's own rules against this library's, on the same nets; and the places where they part.

Usage: python -I -B versus_crucible.py RUN_DIR WORK_DIR

RUN_DIR holds holo_law_run_raw.json. The reference is run as it is, but for its first part, which needs the Pass II
script (not on this machine). Its recall is remembered per net, which changes nothing but the time.
"""
import json, random, runpy, subprocess, sys
from collections import Counter
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(HERE / "oracles"))
import verify_holo_law as V
REF = HERE / "reference/holo_law_pass3_epistemic_firewall.py"


def rows(work):
    """Runs the reference without its Pass II part and gives back its results."""
    s = REF.read_text(encoding="utf-8")
    i, j = s.index('    p2_path = Path("holo_law_pass2_crucible.py")'), s.index("    # Setup 2048-bit (32 x u64) node HVs")
    laws = s[s.index("    L_pl = ["):s.index("    holo_p2_pl")].replace("P2.", "H.")
    work.mkdir(parents=True, exist_ok=True)
    (work / "reference_without_pass2.py").write_text(s[:i] + laws + "\n" + s[j:], encoding="utf-8", newline="\n")
    subprocess.run([sys.executable, "-I", "-B", "reference_without_pass2.py"], cwd=work, check=True, capture_output=True)
    return json.loads((work / "HOLO-LAW-PASS3-RESULTS.json").read_text())


_ref = {}
def kernels():
    if not _ref: _ref["H"] = runpy.run_path(str(REF), run_name="reference")["HoloLawPass3Kernels"]
    return _ref["H"]
flat = lambda m: (m[0],) + m[2] + (m[1],)


def reference_cascade(net, given):
    H = kernels()
    book = [flat(m) for m in net.book]
    recall = H.recall_edge_exact_snap
    # The answers of this net's memory; the reference's own encoding and recall are compared in rows().
    H.recall_edge_exact_snap = staticmethod(lambda holo, s, d, *rest: (net.ask(s, d) is not None, net.ask(s, d), 0, 0))
    try: known, unmasked, _, _ = H.cascading_resurrect_firewall(list(range(net.n)), dict(given), [], [], book, [], {e: i for e, i in net.no.items()}, 204, 72)
    finally: H.recall_edge_exact_snap = staticmethod(recall)
    return known, unmasked


def compare(job):
    name, base, some = job
    drawn = {"small": V.small_net, "deep": V.deep_net}[name]
    out = [Counter() for _ in range(5)]
    longer = Counter()
    def both(k, net, given, who, laws):
        known, unmasked = reference_cascade(net, given)
        right = [known[i][0] == laws[i] for i in known if i not in given]
        out[k].update(nets=1, laws=sum(right), wrong=len(right) - sum(right), innocent=len(set(unmasked) - set(who)), liars=len(set(unmasked) & set(who)))
        if not V.cascade(net, given)[0]["settled"]: longer.update(unsettled=1, settled_in_40=V.cascade(net, given, 40)[0]["settled"])
        if k == 0:
            pairs = [(s, d) for s in range(net.n) for d in range(net.n) if s != d and (s, d) not in net.no]
            longer.update(asked=len(pairs), found=sum(net.ask(*e) is not None for e in pairs), chances=len(pairs) * len(net.book))
    V.each_net(drawn, base, some, both)
    return out, longer


def parting():
    H, X = kernels(), {}
    def net_of(edges, laws, n=8): return V.Net(n, [(s, d, V.compact(laws[s], m or laws[d])) for s, d, m in edges], 1, 900)
    L = V.LAWS
    back = lambda l, s, d: V.carry(l, V.inverse(V.compact(L[s], L[d])))[0]
    lie = V.H(0, 0, 1, 4, 11)
    net = net_of([(0, 3, None), (1, 3, None)], L)
    r = reference_one(net, {i: (back(lie, i, 3), 0, 0, 1) for i in (0, 1)}, 3)
    print(f"  two witnesses that name no origin: reference status {r[0]} tier {r[2]}, here status {V.judge(net, {i: (back(lie, i, 3), 0, 0, 1) for i in (0, 1)}, 3)['status']}")
    lie5 = V.H(1, 0, 3, -3, 9)
    net = net_of([(0, 5, None), (1, 5, None)] + [(i, 6, None) for i in range(5)], L, 7)
    given = {0: back(lie5, 0, 5), 1: back(lie5, 1, 5), 2: L[2], 3: L[3], 4: L[4]}
    known, unmasked = reference_cascade(net, given)
    print(f"  what two unmasked liars vouched for: reference unmasks {unmasked} and keeps their law: {known.get(5, (0,))[0] == lie5}; here kept: {5 in V.cascade(net, given)[1]}")
    net = net_of([(0, 3, None), (1, 3, V.H(0, 0, 1, 4, 15)), (2, 3, None), (0, 4, None), (1, 4, None), (2, 4, None)], L, 5)
    given = {i: L[i] for i in range(3)}
    print(f"  one bad relation among sound laws: reference accuses {reference_cascade(net, given)[1]}, here {V.cascade(net, given)[0]['unmasked']} and relation mask {V.cascade(net, given)[0]['blamed_edges']} blamed")
    st = H.verify_external_probes_strict((1, 0, -2, 3, 5, 0), [(0, 0, 0, 5)] * 2)[0]
    print(f"  one point given twice: reference status {st}, here {V.check_probes(V.I(0, -2, 3, 5), [(0, 0, 0, 5)] * 2)}")
    r, missed = random.Random(5), 0
    for _ in range(300):
        a = V.draw(r, r.randint(0, 2))
        b = V.draw(r, r.randint(0, 2))
        missed += H.select_active_discriminating_probe(a, b, list(range(-8, 9)), list(range(16)))[3] != V.best_probe(a, b, range(16))[1]
    print(f"  best probe not found by the reference: {missed} of 300 pairs, here 0 of 300 (the checker looks at every point)")
    print(f"  two laws on no points at all: reference status {H.select_active_discriminating_probe(L[0], L[1], [], [])[0]}, here {V.VACUOUS}")


def reference_one(net, known, t):
    H, recall = kernels(), kernels().recall_edge_exact_snap
    H.recall_edge_exact_snap = staticmethod(lambda holo, s, d, *rest: (net.ask(s, d) is not None, net.ask(s, d), 0, 0))
    try: return H.resurrect_one_node_firewall(t, known, set(), [], [], [flat(m) for m in net.book], [], net.no, 204, 72)
    finally: H.recall_edge_exact_snap = staticmethod(recall)


def main(run, work):
    said = json.loads((run / "holo_law_run_raw.json").read_text())
    ref = rows(work)
    same = cells = 0
    for row in ref["hl3_g8_sweep_summary"]["all_rows"]:
        at = "g8.%d.%d.%d" % (row["dim_bits"], row["n_banks"], row["codebook_sz"])
        pairs = [(row["unstored_200_false_snaps"], said[f"{at}.false_snaps"])]
        for pct, v in row["recall"].items(): pairs += [(v["hits_of_16"], said[f"{at}.hits{pct[:-3]}"]), (v["wrong_snaps"], said[f"{at}.wrong{pct[:-3]}"])]
        cells += len(pairs)
        same += sum(a == b for a, b in pairs)
    print(f"SWEEP_CELLS_EQUAL_TO_REFERENCE={same}/{cells}")
    print("WHERE THE RULES PART")
    parting()
    print("SAME NETS, BOTH SETS OF RULES (reference | here)")
    kinds = ("clean", "one liar", "two liars", "two in concert", "one bad relation")
    with ProcessPoolExecutor(8) as pool:
        for name, base in (("small", 700_000), ("deep", 800_000)):
            parts = list(pool.map(compare, [(name, base, range(i, 200, 8)) for i in range(8)]))
            for k, kind in enumerate(kinds):
                t = sum((p[0][k] for p in parts), Counter())
                mine = lambda key: said[f"g9.{name}{k}.{key}"]
                assert t["nets"] == mine("nets")
                print(f"  {name:5} {kind:16} {t['nets']} nets: right {t['laws']} | {mine('laws')}, wrong {t['wrong']} | {mine('wrong')}, innocent accused {t['innocent']} | {mine('innocent')}, liars caught {t['liars']} | {mine('liars')}")
            longer = sum((p[1] for p in parts), Counter())
            print(f"  {name:5} still changing after 6 waves: {longer['unsettled']}, of which settled within 40: {longer['settled_in_40']}")
            print(f"  {name:5} relations that were never stored: {longer['asked']} asked for, {longer['found']} found all the same ({longer['chances']} comparisons)")
    return 0 if same == cells else 1


if __name__ == "__main__":
    sys.exit(main(Path(sys.argv[1]), Path(sys.argv[2])))
