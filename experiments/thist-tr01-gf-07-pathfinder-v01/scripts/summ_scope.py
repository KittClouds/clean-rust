import json,sys,collections,statistics as st
d=json.load(open(sys.argv[1]))
g=collections.defaultdict(lambda: collections.defaultdict(list))
for r in d['rows']:
    for a in r['arms']: g[(r['spec'],r['e'],r['frac'],r['kind'])][a['arm']].append(a)
arms=['scoped_relaxed','ball_inc','adaptive50','fb_frontier128','fb_regions128','fb_postfilter512']
print('spec e frac kind | '+' '.join(f'{a[:14]:>14}' for a in arms))
for key,v in g.items():
    cells=[]
    for a in arms:
        x=v.get(a)
        if not x: cells.append('-'); continue
        cells.append(f"{st.median(y['ms'] for y in x):6.3f}/{st.mean(y['recall'] for y in x):.2f}")
    print(f"{key[0][:9]} {key[1]:4} {key[2]:5} {key[3]:12} | "+' '.join(f'{c:>14}' for c in cells))
