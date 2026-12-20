"""Compose SYVE-RESOLVE-RECEIPT.json (+ .sha256) for a022 from the bake-off environment record,
the K1/K2 test log, the K3/K4 result files and the frozen preregistration. Dispositions are computed
mechanically from the preregistered rules in results/R4-K3-PREREGISTRATION-V01.json."""
from pathlib import Path
import hashlib, json, re, sys
import numpy as np

BASE = Path(__file__).resolve().parents[1]
RES = BASE / 'results'
OUT = Path('D:/genesis-odin-syve-resolve-a022')
P = 'R2_E_ZFBXQ_RIDF'
RANK_SETS = ['S01', 'R23', 'ordinary_dev_v02', 'transfer_dev_v02', 'diagnostic_ge_v02', 'longdoc']
ASM_SETS = ['S01', 'R23', 'diagnostic_ge_v02']


def h(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def r4(x):
    return None if x is None else round(float(x), 5)


def main(env_path, out_dir=None):
    env = json.loads(Path(env_path).read_text(encoding='utf-8-sig'))
    prereg = RES / 'R4-K3-PREREGISTRATION-V01.json'
    k3 = {p.stem[3:]: json.loads(p.read_text()) for p in sorted(RES.glob('K3-*.json'))}
    k4 = json.loads((RES / 'K4-scale.json').read_text())
    raw_log = Path(env.get('ring4_log', OUT / 'logs/ring4-test.log')).read_bytes()
    log = raw_log.decode('utf-16') if raw_log[:2] in (b'\xff\xfe', b'\xfe\xff') else raw_log.decode('utf-8-sig', errors='replace')
    lines = [l[l.index('[R4-K'):].strip() for l in log.splitlines() if '[R4-K' in l]
    tests_ok = all(t['exit_code'] == 0 and t['all_successful'] and t['leak_lines'] == 0 for t in env['tests'].values())
    m = re.search(r'fired (\d+)/32 \(3B invocations (\d+)\), 3B resolved (\d+)/32', log)
    tie_fired, tie_resolved = (int(m.group(1)), int(m.group(3))) if m else (0, 0)

    # ── R4-D
    rd = k3['R4-D'][P]
    lex = rd['auroc']['A2_Lex_ord']
    ans_ins, ans_n = rd['answerable_routed_insufficient']
    d_earned = env['tests']['ring4']['exit_code'] == 0 and lex[0] >= 0.80 and lex[1] > 0.50 and ans_ins <= 0.05 * ans_n
    # ── R4-R
    rr = {ds: k3[ds]['ranking'][P]['comparisons']['R4-R vs R4-0']['ndcg10'] for ds in RANK_SETS}
    r_earned = any(v[1] > 0 for v in rr.values()) and all(v[2] >= 0 for v in rr.values())
    # ── R4-A
    ra = {}
    a_gain, a_reg, att_ok = False, False, True
    for ds in ASM_SETS:
        v = k3[ds]['assembly'][P]['variants']['atomic']
        c_rp = v['comparisons']['R4-A vs RankPack']['complete']
        c_sb = v['comparisons']['R4-A vs SameByte']['complete']
        ra[ds] = dict(vs_RankPack=c_rp, vs_SameByte=c_sb, vs_SameItem=v['comparisons']['R4-A vs SameItem']['complete'],
                      vs_TopK10=v['comparisons']['R4-A vs TopK10']['complete'],
                      summary={k: {mm: r4(x) for mm, x in s.items()} for k, s in v['summary'].items()},
                      nonatomic_summary={k: {mm: r4(x) for mm, x in s.items()} for k, s in k3[ds]['assembly'][P]['variants']['nonatomic']['summary'].items()})
        if c_rp[1] > 0 and c_sb[1] > 0:
            a_gain = True
        if c_rp[2] < 0 or c_sb[2] < 0:
            a_reg = True
        if v['summary']['R4-A']['irr_att'] > v['summary']['RankPack']['irr_att']:
            att_ok = False
    a_earned = a_gain and not a_reg and att_ok
    # ── R4-Full
    suff_reg = sum(k3[ds]['ranking'][P]['sufficient_full_regressions'] for ds in RANK_SETS)
    suff_n = sum(k3[ds]['ranking'][P]['sufficient_n'] for ds in RANK_SETS)
    full = {ds: k3[ds]['ranking'][P]['comparisons']['R4-Full vs R4-0']['ndcg10'] for ds in RANK_SETS}
    full_nonreg = all(v[2] >= 0 for v in full.values())
    f_earned = d_earned and (r_earned or a_earned) and suff_reg == 0 and full_nonreg and tie_fired == 32

    def disp(x):
        return 'EARNED' if x else 'HOLD'

    # ── K4 summary
    k4s = {}
    target_met = True
    for n, e in k4.items():
        k4s[n] = dict(build_ms=round(e['build_ms']), index_bytes=e['index_bytes'], peak_working_set_bytes=e['peak_working_set_bytes'],
                      resolve_ws_struct_bytes=e['resolve_ws_struct_bytes'], ws_heap_bytes=e['ws_heap_bytes'],
                      sufficient_fastpath_warm_allocs=e['sufficient_fastpath_warm_allocs'], raw_sha256=e['raw_sha256'], by_g={})
        raw = OUT / f'raw/scale-{n}.txt'
        rows = np.array([list(map(int, l.split()[1:])) for l in raw.read_text().splitlines() if l.startswith('t ')])
        for g, ge in e['by_g'].items():
            pub = ge['public']
            sel = rows[(rows[:, 2] == int(g)) & (rows[:, 4] == 0)]  # rep n g kind acl arm ns state ... qi
            st = {(x[0], x[11]): x[7] for x in sel if x[5] == 2}
            suff = {k for (rep, k), s_ in st.items() if s_ == 1}
            def med(arm):
                per = {}
                for x in sel:
                    if x[5] == arm and x[11] in suff:
                        per.setdefault(x[11], []).append(x[6])
                return {k: float(np.median(v)) for k, v in per.items()}
            m0, m2 = med(0), med(2)
            abs_over = float(np.median([m2[k] - m0[k] for k in suff if k in m0 and k in m2])) if suff else float('nan')
            fp_all = sel[sel[:, 5] == 2][:, 6]
            ov = pub['sufficient_overhead_vs_ring2_k10_median']
            if ov is None or ov >= 0.02:
                target_met = False
            k4s[n]['by_g'][g] = dict(
                sufficient_overhead_vs_ring2_k10_median_pct=r4(100 * ov) if ov is not None else None,
                sufficient_overhead_vs_ring2_kP_median_pct=r4(100 * pub['sufficient_overhead_vs_ring2_kP_median']) if pub['sufficient_overhead_vs_ring2_kP_median'] is not None else None,
                sufficient_abs_overhead_us=round(abs_over / 1e3, 2),
                ring2_k10_us_p50_p95=[r4(pub['ring2_k10_ns_p50'] / 1e3), r4(pub['ring2_k10_ns_p95'] / 1e3)],
                r4d_corpus_amortised_us_p50_p95=[r4(np.quantile(fp_all, .5) / 1e3), r4(np.quantile(fp_all, .95) / 1e3)],
                pass2_us_p50_p95=[r4(pub['pass2_ns_p50'] / 1e3) if pub['pass2_ns_p50'] else None, r4(pub['pass2_ns_p95'] / 1e3) if pub['pass2_ns_p95'] else None],
                pass2_rows=pub['pass2_rows'],
                r4a_us_p50_p95=[r4(pub['r4a_ns_p50'] / 1e3), r4(pub['r4a_ns_p95'] / 1e3)],
                r4full_us_p50_p95=[r4(pub['r4full_ns_p50'] / 1e3), r4(pub['r4full_ns_p95'] / 1e3)],
                plateau_suppressed=[pub['plateau_suppressed_rows'], pub['plateau_rows']],
                acl_1pct=dict(r4full_us_p50_p95=[r4(ge['acl_1pct']['r4full_ns_p50'] / 1e3), r4(ge['acl_1pct']['r4full_ns_p95'] / 1e3)],
                              ring2_k10_us_p50_p95=[r4(ge['acl_1pct']['ring2_k10_ns_p50'] / 1e3), r4(ge['acl_1pct']['ring2_k10_ns_p95'] / 1e3)]),
                states_public=pub['states'])

    ranking = {}
    for ds in RANK_SETS:
        rk = k3[ds]['ranking'][P]
        ranking[ds] = dict(n=rk['n'], arms={a: {k: r4(v) for k, v in m.items()} for a, m in rk['arms'].items()},
                           comparisons={c: dict(ndcg10=[r4(x) for x in v['ndcg10']], recall10=[r4(x) for x in v['recall10']],
                                                mrr10=[r4(x) for x in v['mrr10']], wtl=v['wtl_ndcg10']) for c, v in rk['comparisons'].items()},
                           router=rk['router'], sufficient_full_regressions=rk['sufficient_full_regressions'], sufficient_n=rk['sufficient_n'],
                           tie=rk['tie'], rm3=rk['rm3'])
        sec = k3[ds]['ranking']['R2_B_OLXQ']
        ranking[ds]['secondary_R2_B_OLXQ'] = {c: [r4(x) for x in v['ndcg10']] for c, v in sec['comparisons'].items() if c in ('R4-R vs R4-0', 'R4-Full vs R4-0')}

    sentinels = k3['sentinels_v02']['rows']
    unobs = k3['diag_unobservable_v02']['rows']
    did_not_work = []
    if not d_earned:
        cf = rd['confusion']
        ins = lambda k: f"{cf[k]['INSUFFICIENT']}/{sum(cf[k].values())}"
        did_not_work.append(f"R4-D A2-Lex router AUROC {lex[0]:.4f} [{lex[1]:.4f}, {lex[2]:.4f}] misses the preregistered 0.80 bar; R2.3 corpus-absent Q24/Q27/Q52/Q53 INSUFFICIENT {ins('R23_absent')} (rest PARTIAL_GAP); missing-entity battery INSUFFICIENT {ins('missing_entity')} ({cf['missing_entity']['SUFFICIENT']} SUFFICIENT); zero-overlap INSUFFICIENT {ins('zero_overlap')}")
    did_not_work.append('A2-Neg: all 16 "without stating" queries route SUFFICIENT (LEXICALLY_INDISTINGUISHABLE_NEGATION_RESIDUAL, AUROC %.4f, below chance as predicted)' % rd['auroc']['A2_Neg_ord'][0])
    if not r_earned:
        did_not_work.append('R4-R vs R4-0 nDCG@10: no dataset with CI lower bound > 0 (S01 %+.4f [%+.4f, %+.4f]); GEN-00 rankings unchanged although Pass 2 ran on PARTIAL_GAP queries' % tuple(rr['S01']))
    did_not_work.append('Passage anchoring on the long-doc fixture: R4-R (anchored) vs R4-R-WholeDoc nDCG@10 %+.4f [%+.4f, %+.4f]; whole-doc RM3 was not worse' % tuple(k3['longdoc']['ranking'][P]['comparisons']['R4-R vs R4-R-WholeDoc']['ndcg10']))
    if not a_earned:
        did_not_work.append('R4-A (fixed, atomic) Complete@Budget equals RankPack and SameByte on S01/R2.3/diagnostic_ge_v02 (no wins); gains only vs TopK10 and SameItem controls; adaptive-stop (U<0.10) loses completeness')
    did_not_work.append('9 historical PACKING_BUDGET_STARVATION/attachment queries: 0/9 complete for every arm and control; each witness is byte-identical (title+text) to >=15 attachment-bearing distractors, so no runtime-observable signal separates it')
    did_not_work.append(f'Tie-triggered 3B resolves {tie_resolved}/32 synthetic minimal pairs (trigger fires {tie_fired}/32)')
    if not target_met:
        rel = [g['sufficient_overhead_vs_ring2_k10_median_pct'] for e in k4s.values() for g in e['by_g'].values() if g['sufficient_overhead_vs_ring2_k10_median_pct'] is not None]
        ab = [g['sufficient_abs_overhead_us'] for e in k4s.values() for g in e['by_g'].values()]
        did_not_work.append(f'K4 SUFFICIENT fast-path overhead target (<2%) not met: median relative overhead vs Ring 2 @10 {min(rel):.0f}-{max(rel):.0f}% on microsecond needle queries (absolute median {min(ab):.1f}-{max(ab):.1f} us per query, from the per-group d1/d2 probes)')

    receipt = dict(
        schema='orraea-odin-syve-resolve-receipt-v1',
        attempt=dict(campaign='ginger-kitsune-odin-lab-v01', run='syve-resolve', attempt='a022',
                     local_id='research-run-ginger-kitsune-odin-lab-v01-syve-resolve-a022', operator='Frizz',
                     package='Orraea-Odin/syve-resolve (package syve_resolve)', date='2026-12-17'),
        status='partial', authority='proposed', disposition_overall='HOLD' if not (d_earned or r_earned or a_earned or f_earned) else 'MIXED',
        review=dict(kind='AI-only, single agent (Claude Code session); not human-adjudicated or independently verified'),
        environment=dict(odin=env['odin'], flags=env['flags'], bench_sha256=env['bench_sha256'], ring4_test_exe_sha256=env['ring4_test_exe_sha256'],
                         source_manifest='results/SYVE-RESOLVE-SOURCE-MANIFEST-V01.json', source_manifest_sha256=env['source_manifest_sha256']),
        immutability=dict(pinned_before=env['pinned_before'], pinned_after=env['pinned_after'], lower_ring_src_unchanged=env['lower_ring_src_unchanged'],
                          rust_rust_native_status_empty=env['rust_status_empty'], bm25_references_in_src=env['bm25_in_src'], edits_to_lower_rings=0),
        preregistration=dict(path='results/R4-K3-PREREGISTRATION-V01.json', sha256=h(prereg)),
        gates=dict(
            K1_K2=dict(tests=env['tests'], all_pass_zero_leaks=tests_ok, log_lines=lines),
            K3=dict(primary_profile=P, ranking=ranking,
                    r4d=dict(primary=rd, secondary=k3['R4-D']['R2_B_OLXQ']['auroc']),
                    r4a=ra, sentinels=sentinels, diag_unobservable=unobs,
                    missing_entity_battery_sha256=hashlib.sha256(json.dumps(k3['diagnostic_ge_v02'].get('missing_entity_battery'), sort_keys=True).encode()).hexdigest(),
                    result_files={p.name: dict(bytes=p.stat().st_size, sha256=h(p)) for p in sorted(RES.glob('K3-*.json'))},
                    raw_provenance={ds: k3[ds].get('provenance') for ds in k3 if 'provenance' in k3[ds]}),
            K4=dict(summary=k4s, overhead_target_lt_2pct_met=target_met, result_file=dict(path='results/K4-scale.json', sha256=h(RES / 'K4-scale.json')))),
        dispositions={
            'R4-D': dict(disposition=disp(d_earned), a2_lex_auroc_ord=lex, a2_lex_auroc_cfull=rd['auroc']['A2_Lex_cfull'], answerable_routed_insufficient=[ans_ins, ans_n]),
            'R4-R': dict(disposition=disp(r_earned), ndcg10_vs_R4_0=rr),
            'R4-A': dict(disposition=disp(a_earned), complete_gain_vs_rankpack_and_samebyte=a_gain, significant_regression=a_reg, irr_attachment_not_above_rankpack=att_ok),
            'R4-Full': dict(disposition=disp(f_earned), sufficient_regressions=[suff_reg, suff_n], ndcg10_vs_R4_0=full, nonregression=full_nonreg, tie_trigger_fired=tie_fired, tie_3b_resolved=tie_resolved),
        },
        freeze='HOLD: RING-4-FREEZE-V01.md not written (no arm EARNED)' if not (d_earned or r_earned or a_earned) else 'see dispositions',
        incumbent='Ring 2 syve-weave v0.1 (a020) stays incumbent',
        did_not_work=did_not_work,
        artifacts_off_repo=dict(root=str(OUT), note='binaries, raw bench rows, logs; hashes recorded above'),
    )
    dest = Path(out_dir) if out_dir else BASE
    path = dest / 'SYVE-RESOLVE-RECEIPT.json'
    with path.open('x') as f:
        json.dump(receipt, f, indent=1)
    digest = h(path)
    (dest / 'SYVE-RESOLVE-RECEIPT.json.sha256').write_text(f'{digest}  SYVE-RESOLVE-RECEIPT.json\n', encoding='ascii')
    print('receipt', digest, {k: v['disposition'] for k, v in receipt['dispositions'].items()})


if __name__ == '__main__':
    main(*sys.argv[1:3])
