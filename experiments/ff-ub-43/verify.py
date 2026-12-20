"""Independent directed semantics and certificate validation, post-commit only."""
import numpy as np

def label(row):
    reach=np.zeros((40,40),bool)
    for f in row['facts']: reach[f['child'],f['parent']]=True
    for k in range(40): reach |= reach[:,k,None]&reach[k,None,:]
    assert not reach.diagonal().any()
    current=row['start']; parents={f['child']:f['parent'] for f in row['facts']}
    assert len(parents)==len(row['facts'])
    if reach[current,row['goal']]: return 0
    seen=set()
    while current in parents:
        assert current not in seen; seen.add(current); current=parents[current]
    return 1 if row['complete'][current] else 2

def certificate(row,p):
    if not p['valid']: return p['label']==3
    current=row['start']; seen={current}; supporting=[]; n=len(row['facts'])
    for s in p['steps']:
        if s['current']!=current or not s['accepted']: return False
        choice=s['choice']
        if choice==n:
            return (not any(f['child']==current for f in row['facts']) and current!=row['goal']
                and p['supporting']==supporting and p['label']==(1 if row['complete'][current] else 2))
        f=row['facts'][choice]
        if f['child']!=current or f['parent'] in seen: return False
        current=f['parent']; seen.add(current); supporting.append(choice)
    return current==row['goal'] and p['label']==0 and p['supporting']==supporting
