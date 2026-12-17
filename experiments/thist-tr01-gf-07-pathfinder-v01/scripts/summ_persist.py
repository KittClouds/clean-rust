import json,sys,collections
d=json.load(open(sys.argv[1]))
print('stale-outsider:',[(s['step'],s.get('frontier_ok'),s.get('stale_ok'),s.get('immune_ok')) for s in d['stale_outsider']['steps'][1:]])
print('spec e regime cad reads | serve ms per read: stateless immune frontier | lifecycle frontier/immune | frontier im/rep/rec | wrong(sl,im,fr,stale,latest) floorbad')
for r in d['lifecycle']:
    E={x['engine']:x for x in r['engines']}
    pr=lambda n: 1e3*E[n]['serve_s']/max(r['reads'],1)
    f=E['frontier']
    print(f"{r['spec'][:21]:21} {r['e']:4} {r['regime']:6} {r['cadence']:3} {r['reads']:5} | {pr('stateless'):7.3f} {pr('immune'):7.3f} {pr('frontier'):7.3f} | {E['immune']['lifecycle_s']/E['frontier']['lifecycle_s']:5.2f} | {f['immune_reads']}/{f['repaired_reads']}/{f['recomputed_reads']} | {[E[n]['wrong_reads'] for n in ['stateless','immune','frontier','frontier_stale','immune_latest']]} {[E[n]['floor_violations'] for n in ['stateless','immune','frontier']]}")
print('motion:')
for m in d['motion']:
    print(f"{m['spec'][:21]:21} {m['e']:4} {m['step']:10} reuse {m['reused']}/{m['moves']} wrong {m['wrong']} floorbad {m['floor_violations']} time stateless {m['stateless_s']*1e3:.1f} ms motion {m['motion_s']*1e3:.1f} ms")
