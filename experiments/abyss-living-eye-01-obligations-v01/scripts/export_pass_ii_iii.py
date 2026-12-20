"""Export the ORIGINAL Pass II and Pass III populations as event streams, using the archive scripts' own classes.

usage: python -I -B export_pass_ii_iii.py <replayed pass_ii dir> <replayed pass_iii dir> <out dir>
The loops below repeat the scripts' draws in order. They are accepted only because re-running the scripts' own
observers over them reproduces every number in the archive's result files.
"""
import importlib.util, json, random, sys
from pathlib import Path


def load(d, name):
    spec = importlib.util.spec_from_file_location(name, Path(d) / f"{name}.py")
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)  # definitions only; main code is guarded
    return m, json.loads((Path(d) / f"{name}_results.json").read_text())


II, II_RES = load(sys.argv[1], "abyss_living_eye_pass_ii")
III, III_RES = load(sys.argv[2], "abyss_living_eye_pass_iii")
OUT = Path(sys.argv[3])
OUT.mkdir(parents=True, exist_ok=True)


def numerical():
    m = II
    N, D, K, STEPS, TRIALS = m.N, m.D, m.K, m.STEPS, m.TRIALS
    rng = random.Random(m.SEED)
    fams = []
    stats_all = {}
    for family in ['query_walk', 'returning_query', 'sparse_mutation', 'mixed', 'ties', 'wide_margin']:
        stats = {x: dict(tasks=0, zero_read_certificates=0, exact_refreshes=0, initial_interval_checks=0, max_refreshes=0)
                 for x in ['anchor', 'rolling', 'directional']}
        trials = []
        for trial in range(TRIALS):
            q = tuple(rng.randint(-20, 20) for _ in range(D)); q0 = q
            X = {i: tuple(rng.randint(-60, 60) for _ in range(D)) for i in range(N)}
            if family == 'wide_margin':
                q = (20,) + (0,) * (D - 1); q0 = q
                X = {i: (1000 * (N - i),) + x[1:] for i, x in X.items()}
            if family == 'ties':
                for i in range(1, N, 2):
                    X[i] = X[i - 1]
            eyes = {x: m.Eye(q, X, x) for x in stats}
            rec = dict(q=q, X=[X[i] for i in range(N)], steps=[])
            for step in range(1, STEPS + 1):
                if family in ('query_walk', 'mixed', 'ties', 'returning_query', 'wide_margin'):
                    if family == 'returning_query' and step % 2 == 0:
                        q = q0
                    else:
                        dq = [0] * D
                        dq[rng.randrange(1 if family == 'wide_margin' else 0, D)] = rng.choice([-1, 1])
                        q = m.add(q, dq)
                edits, sent = {}, []
                if family in ('sparse_mutation', 'mixed', 'ties'):
                    for i in rng.sample(range(N), 3):
                        old = X[i]; dx = [0] * D
                        dx[rng.randrange(D)] = rng.choice([-3, -2, -1, 1, 2, 3])
                        X[i] = m.add(old, dx)
                        edits[i] = (None, m.l1(dx)); sent.append((i, dx))
                truth = {i: m.dot(q, x) for i, x in X.items()}
                reference = sorted(truth, key=lambda i: (-truth[i], i))[:K]
                ev = dict(q=q, edits=sent, ref=reference, iv={}, reads={})
                for name, eye in eyes.items():
                    s = stats[name]
                    L, U = eye.advance(q, step - 1, step, edits)
                    ev["iv"][name] = [[L[i], U[i]] for i in range(N)]
                    s['initial_interval_checks'] += N
                    reads = 0; w = m.cert(L, U)
                    order = []
                    while w is None:
                        i = max((i for i in L if L[i] != U[i]), key=lambda j: m.key(U[j], j))
                        eye.refresh(i, q, truth[i], m.l1(X[i]), tuple(map(abs, X[i])), L, U); reads += 1
                        order.append(i)
                        w = m.cert(L, U)
                    assert w == reference
                    ev["reads"][name] = order
                    s['tasks'] += 1; s['exact_refreshes'] += reads; s['zero_read_certificates'] += reads == 0
                    s['max_refreshes'] = max(s['max_refreshes'], reads)
                rec["steps"].append(ev)
            trials.append(rec)
        stats_all[family] = stats
        fams.append(dict(family=family, trials=trials, expected=stats))
    assert stats_all == II_RES["numerical"]["families"], "numerical export does not reproduce the archive"
    return dict(n=N, d=D, k=K, families=fams)


def structural():
    m = II
    rng = random.Random(m.SEED + 1)
    fams, stats_all = [], {}
    for family, p in [('sparse', .06), ('dense', .17), ('bridge', 0)]:
        st = dict(tasks=0, retained_path=0, retained_cut=0, reacquired=0, repairs_with_unchanged_answer=0, answer_changes=0, checks=0)
        trials = []
        for trial in range(64):
            n = 20; s, t = 0, n - 1
            E = {(u, v) for u in range(n) for v in range(n) if u != v and rng.random() < p}
            if family == 'bridge':
                E = {(i, i + 1) for i in range(n - 1)}
            rec = dict(edges=sorted(E), steps=[])
            kind, C = m.bfs(n, E, s, t); last = kind == 'path'
            for step in range(48):
                before = E.copy()
                e = (9, 10) if family == 'bridge' and step % 3 == 0 else tuple(rng.sample(range(n), 2))
                if e in E:
                    E.remove(e)
                else:
                    E.add(e)
                added, deleted = E - before, before - E
                survives = (not (C & deleted)) if kind == 'path' else not any(u in C and v not in C for u, v in added)
                if survives:
                    st['retained_' + kind] += 1
                else:
                    kind, C = m.bfs(n, E, s, t); st['reacquired'] += 1
                    st['repairs_with_unchanged_answer'] += (last == (kind == 'path'))
                actual = m.reference(n, E, s, t)
                assert (kind == 'path') == actual
                st['checks'] += 1; st['tasks'] += 1; st['answer_changes'] += last != actual; last = actual
                rec["steps"].append(dict(added=sorted(added), deleted=sorted(deleted), reach=actual, survived=survives))
            trials.append(rec)
        stats_all[family] = st
        fams.append(dict(family=family, trials=trials, expected=st))
    assert stats_all == II_RES["structural"], "structural export does not reproduce the archive"
    return dict(n=20, families=fams)


def pass_iii():
    m = III
    N, D, K, TRIALS, STEPS = m.N, m.D, m.K, m.TRIALS, m.STEPS
    rng = random.Random(m.SEED)
    fams, results = [], {}
    checks = dict(ordered=0, initial_intervals=0, positive_witnesses=0, negative_witnesses=0)
    for family in ['sparse', 'dense', 'gate', 'ties']:
        stats = {x: dict(tasks=0, structural_acquisitions=0, score_acquisitions=0, zero_acquisition=0, invalidated_witnesses=0,
                         unresolved_after_delivery=0, underfilled=0, changed_answer=0) for x in ['structural_first', 'coupled']}
        trials = []
        for trial in range(TRIALS):
            q = tuple(rng.randint(-10, 10) for _ in range(D))
            X = {i: tuple(rng.randint(-40, 40) for _ in range(D)) for i in range(1, N + 1)}
            if family == 'ties':
                for i in range(2, N + 1, 2):
                    X[i] = X[i - 1]
            p = .13 if family == 'dense' else .025
            E = {(u, v) for u in range(N + 1) for v in range(1, N + 1) if u != v and rng.random() < p}
            if family == 'gate':
                E = {(0, i) for i in range(1, 7)} | {(12, i) for i in range(13, N + 1)}
                q = (10,) + (0,) * (D - 1)
                X = {i: ((1000 if i == 12 else 100 - i),) + x[1:] for i, x in X.items()}
            eyes = {x: m.Eye(E, q, X, x) for x in stats}; last, _ = m.reference(E, q, X)
            rec = dict(q=q, X=[X[i] for i in range(1, N + 1)], edges=sorted(E), first=last, steps=[])
            for step in range(1, STEPS + 1):
                dq = [0] * D
                dq[rng.randrange(1 if family == 'gate' else 0, D)] = rng.choice([-1, 1]); q = m.add(q, dq)
                old = E.copy()
                e = (0, 12) if family == 'gate' and step % 4 == 0 else (rng.randrange(N + 1), rng.randrange(1, N + 1))
                if e[0] != e[1]:
                    if e in E:
                        E.remove(e)
                    else:
                        E.add(e)
                edits, sent = {}, []
                for i in rng.sample(list(X), 2):
                    dx = [0] * D; dx[rng.randrange(D)] = rng.choice([-2, 2]); X[i] = m.add(X[i], dx)
                    edits[i] = m.l1(dx); sent.append((i, dx))
                ref, reach = m.reference(E, q, X)
                for name, eye in eyes.items():
                    L, U, invalid = eye.advance(q, step - 1, step, E - old, old - E, edits)
                    checks['initial_intervals'] += N
                    W, nw, ns = eye.solve(q, L, U, lambda i: m.witness(E, i), lambda i: (m.dot(q, X[i]), tuple(map(abs, X[i]))))
                    assert W == ref; checks['ordered'] += 1
                    for i, w in eye.st.items():
                        if w is not None:
                            checks['positive_witnesses' if w[0] == 'path' else 'negative_witnesses'] += 1
                    s = stats[name]; s['tasks'] += 1; s['structural_acquisitions'] += nw; s['score_acquisitions'] += ns
                    s['zero_acquisition'] += nw + ns == 0; s['invalidated_witnesses'] += invalid
                    s['unresolved_after_delivery'] += sum(w is None for w in eye.st.values())
                    s['underfilled'] += len(W) < K; s['changed_answer'] += W != last
                last = ref
                rec["steps"].append(dict(q=q, added=sorted(E - old), deleted=sorted(old - E), edits=sent, ref=ref, reach=sorted(reach)))
            trials.append(rec)
        results[family] = stats
        fams.append(dict(family=family, trials=trials, expected=stats))
    assert results == III_RES["families"] and checks == III_RES["checks"], "Pass III export does not reproduce the archive"
    return dict(n=N, d=D, k=K, families=fams, checks=checks)


for name, f in (("pass2_numerical", numerical), ("pass2_structural", structural), ("pass3", pass_iii)):
    (OUT / f"{name}.json").write_text(json.dumps(f(), separators=(",", ":")))
    print(name, "reproduces the archive's numbers;", (OUT / f"{name}.json").stat().st_size, "bytes")
