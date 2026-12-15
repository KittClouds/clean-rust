"""Supervision and scoring only. Inference/executor never import this module."""
from worlds import NODES


def validate(row):
    successors={}
    for i,f in enumerate(row['facts']):
        assert f['premise_id']==i
        assert f['child'] not in successors and f['child']!=f['parent']
        successors[f['child']]=(f['parent'],f['premise_id'])
    for start in range(NODES):
        current=start; seen=set()
        while current in successors:
            assert current not in seen,'cycle'
            seen.add(current); current=successors[current][0]
    return successors


def solve(row):
    successors=validate(row); current=row['start']; trace=[]
    for _ in range(NODES):
        if current==row['goal']: return 0,trace
        edge=successors.get(current)
        if edge is None:
            trace.append(dict(current=current,target=len(row['facts']),stop=True))
            return (1 if row['complete'][current] else 2),trace
        parent,pid=edge
        trace.append(dict(current=current,target=pid,stop=False))
        current=parent
    raise AssertionError('acyclic bound exceeded')
