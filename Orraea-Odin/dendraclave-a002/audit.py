"""Post-freeze adversarial audit; no changes to the sealed observer."""
from oracle import *
from campaign import binding
assert __debug__
freeze=json.loads((root/'FREEZE.json').read_text())
assert freeze['bindings']==binding()
pair_counts=Counter()
for a,b in it.combinations(perms,2):
    labelled=[(x,f[x],s) for s,f in [(7,a),(2,b)] for x in (0,1,2)]
    assert solve(labelled)[0]==ID
    blind=[(x,y,i) for i,(x,y) in enumerate(sorted((x,y) for x,y,s in labelled))]
    pair_counts[solve(blind)[0]]+=1
    solve(blind,275)
for bit in range(2):
    assert fit(1,[0,1],[bit,bit],[],bij=True)[0]==REF
# Complete prefix readback, seed and host checks are separate from qualification.
p=json.loads((root/'public.json').read_bytes())
s=json.loads((root/'sealed.json').read_bytes())
assert hashlib.sha256(bytes.fromhex(s['reveal'])).hexdigest()==freeze['commitment']
assert digest(root/'public.json')==freeze['public']
for trial in (p['development'],p['admission'],s['sealed']):
    assert sum((Counter(row) for row in trial['rows']),Counter())==trial['aggregate']
    for row in trial['rows']:
        assert row['map_applications']==192*row['reads']
        assert row['maps']==1 and row['cold_pivot_visits']==9
        assert row.get('random_refuted',0)+row.get('random_agreement',0)==16
# Enumerate actual pivot reductions for cold frame expansion, same ordered rows.
pivots={}
visits=[]
for x in [*frame(4),*range(16)]:
    row=1+2*x
    n=0
    while row:
        bit=row&-row
        n+=1
        if bit not in pivots:
            pivots[bit]=row
            break
        row^=pivots[bit]
    visits.append(n)
assert sum(visits[:5])==9
print(json.dumps(dict(all_pairs_linked=276,blind=dict(pair_counts),cold_visits=visits,
    cold_with_table=sum(visits),readback=True)))
