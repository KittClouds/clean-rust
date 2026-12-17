import json,sys,collections,statistics as st
d=json.load(open(sys.argv[1]))
g=collections.defaultdict(lambda: collections.defaultdict(list)); c=collections.defaultdict(list)
for r in d['rows']:
    key=(r['spec'],r['e'])
    for a in r['arms']: g[key][a['arm']].append(a['ms'])
    c[key].append(r['census'])
arms=[a for a in ['exhaustive','scan','relaxed','ball','ball_inc','adaptive50','planner25','grouped4','grouped16','ta1','ta8','ta_adapt'] if any(a in v for v in g.values())]
print('spec e | ball% relax% rho_ecc compw | '+' '.join(f'{a[:7]:>7}' for a in arms))
for key in g:
    cs=c[key]
    print(f"{key[0]:24s} {key[1]:5} | {100*st.mean(x['ball_frac'] for x in cs):5.1f} {100*st.mean(x['relaxed_frac'] for x in cs):5.1f} {st.mean(x['rho_ecc'] for x in cs):6.2f} {st.mean(x['competitive_wells'] for x in cs):6.1f} | "+' '.join(f"{st.median(g[key][a]):7.2f}" for a in arms))
# planner regret: per cell, planner median / min(relaxed, ball) median
if 'planner25' in arms:
    reg=[]
    for key in g:
        best=min(st.median(g[key]['relaxed']),st.median(g[key]['ball']))
        reg.append((st.median(g[key]['planner25'])/best, st.median(g[key]['planner25'])/st.median(g[key]['relaxed']), key))
    reg.sort()
    print('planner/min(relaxed,ball): median %.2f, max %.2f; cells <=1.25: %d/%d; planner/relaxed max %.2f' % (st.median(x[0] for x in reg), reg[-1][0], sum(x[0]<=1.25 for x in reg), len(reg), max(x[1] for x in reg)))
    print('worst cells', [(round(a,2),k) for a,_,k in reg[-4:]])
