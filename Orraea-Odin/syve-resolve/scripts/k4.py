"""Gate R4-K4 scale bake-off for syve-resolve a022 (5 rotated reps; 10K/100K/500K; g = 8/32/128; 1% ACL).
Raw timing rows stay on D:; the compact summary goes to ../results/K4-scale.json."""
from pathlib import Path
import hashlib, json, subprocess, sys
import numpy as np

BASE = Path(__file__).resolve().parents[1]
BIN = Path('D:/genesis-odin-syve-resolve-a022/bin/main.exe')
RAW = Path('D:/genesis-odin-syve-resolve-a022/raw')
ARM = {0: 'ring2_k10', 1: 'ring2_kP64', 2: 'r4d_fastpath', 3: 'r4r', 4: 'r4full', 5: 'r4a'}
KIND = {0: 'S_needle', 1: 'P_random', 2: 'T_plateau'}


def q(xs, p):
    return float(np.quantile(xs, p)) if len(xs) else None


def main(ns):
    RAW.mkdir(parents=True, exist_ok=True)
    out = {}
    for n in ns:
        pkt = RAW / f'scale-{n}.json'
        pkt.write_text(json.dumps(dict(mode='scale', docs=[], attach=[], queries=[], budget=[24, 32768, 1500], ring3=False,
                                       n=n, reps=5, seed=11400714819323198485, gs=[8, 32, 128])))
        res = subprocess.run([str(BIN), str(pkt)], stdout=subprocess.PIPE)
        res.check_returncode()
        raw = res.stdout
        (RAW / f'scale-{n}.txt').write_bytes(raw)
        rows, allocs, head, peak = [], [], None, None
        for line in raw.decode().splitlines():
            f = line.split()
            if f[0] == 't':
                rows.append(list(map(int, f[1:])))
            elif f[0] == 'alloc':
                allocs.append(list(map(int, f[1:])))
            elif f[0] == 'scale':
                head = f[1:]
            elif f[0] == 'peak':
                peak = list(map(int, f[1:]))
        r = np.array(rows)  # rep n g kind acl arm ns state pass2 suppressed clusters qi
        entry = dict(raw_sha256=hashlib.sha256(raw).hexdigest(), raw_bytes=len(raw), build_ms=float(head[1]), index_bytes=int(head[2]),
                     resolve_ws_struct_bytes=int(head[3]), ws_heap_bytes=int(head[4]), needles=int(head[5]),
                     peak_working_set_bytes=peak[0],
                     sufficient_fastpath_warm_allocs=dict(rows=len(allocs), allocs=sum(a[2] for a in allocs), reallocs=sum(a[3] for a in allocs), bytes=sum(a[4] for a in allocs)),
                     by_g={})
        for g in (8, 32, 128):
            e = {}
            for acl in (0, 1):
                sel = r[(r[:, 2] == g) & (r[:, 4] == acl)]
                # state per query from the R4-D fast-path arm
                st = {(row[0], row[11]): row[7] for row in sel if row[5] == 2}
                def med_by_query(arm, cond=lambda row: True):
                    per = {}
                    for row in sel:
                        if row[5] == arm and cond(row):
                            per.setdefault(row[11], []).append(row[6])
                    return {k: float(np.median(v)) for k, v in per.items()}
                suff = {k for (rep, k), s in st.items() if s == 1}
                r2 = med_by_query(0)
                r2p = med_by_query(1)
                fp = med_by_query(2)
                ov10 = [fp[k] / r2[k] - 1 for k in suff if k in r2 and r2[k] > 0]
                ov64 = [fp[k] / r2p[k] - 1 for k in suff if k in r2p and r2p[k] > 0]
                p2 = [row[6] for row in sel if row[5] == 3 and row[8] == 1]
                asm = [row[6] for row in sel if row[5] == 5]
                full = [row[6] for row in sel if row[5] == 4]
                r2all = [row[6] for row in sel if row[5] == 0]
                e['acl_1pct' if acl else 'public'] = dict(
                    queries=len({row[11] for row in sel}), states={s: sum(1 for v in st.values() if v == s) for s in (0, 1, 2)},
                    sufficient_queries=len(suff),
                    sufficient_overhead_vs_ring2_k10_median=q(ov10, .5), sufficient_overhead_vs_ring2_k10_p95=q(ov10, .95),
                    sufficient_overhead_vs_ring2_kP_median=q(ov64, .5),
                    ring2_k10_ns_p50=q(r2all, .5), ring2_k10_ns_p95=q(r2all, .95),
                    pass2_ns_p50=q(p2, .5), pass2_ns_p95=q(p2, .95), pass2_rows=len(p2),
                    r4a_ns_p50=q(asm, .5), r4a_ns_p95=q(asm, .95),
                    r4full_ns_p50=q(full, .5), r4full_ns_p95=q(full, .95),
                    plateau_suppressed_rows=int(sum(1 for row in sel if row[5] == 4 and row[9] == 1)),
                    plateau_rows=int(sum(1 for row in sel if row[5] == 4 and row[3] == 2)))
            out.setdefault(str(n), entry)['by_g'][str(g)] = e
        print(n, json.dumps(entry['by_g'], default=str)[:600], flush=True)
    path = BASE / 'results' / 'K4-scale.json'
    prev = json.loads(path.read_text()) if path.exists() else {}
    prev.update(out)
    path.write_text(json.dumps(prev, separators=(',', ':')))


if __name__ == '__main__':
    main([int(x) for x in sys.argv[1:]] or [10000, 100000, 500000])
