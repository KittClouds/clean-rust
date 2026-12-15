import json,sys,collections,statistics as st
d=json.load(open(sys.argv[1]))
for s in d['specs']: print({k:(round(v,4) if isinstance(v,float) else v) for k,v in s.items()})
g=collections.defaultdict(lambda: collections.defaultdict(list))
for r in d['rows']:
    for a in r['arms']: g[(r['spec'],r['e'])][a['arm']].append(a)
arms=['relaxed','ball','ball_inc','fb_frontier128','fb_ta32','fb_ta128','fb_ta512','fb_approx32']
print('spec e | '+' '.join(f'{a:>16}' for a in arms))
for key,v in g.items():
    cells=[]
    for a in arms:
        x=v[a]; ms=st.median(y['ms'] for y in x); rec=st.mean(y['recall'] for y in x); dots=st.mean(y['work']['dots'] for y in x)
        cells.append(f"{ms:6.2f}/{dots:6.0f}/{rec:.2f}")
    print(f"{key[0]:20s} {key[1]:5} | "+' '.join(f'{c:>16}' for c in cells))
