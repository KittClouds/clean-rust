"""Standalone mathematical control, Python 3.10+. No project code, tasks or seeds.
Unit tree size, pure constant-free four-valued NOT, AND, OR. A table stores
the minimum cost for each denotation, not every tied representative.
"""
from itertools import combinations_with_replacement, product
from functools import lru_cache
import json

@lru_cache(None)
def planes(v):
    mask = (1 << (4**v)) - 1
    bits = [mask // ((1 << (1 << j)) + 1) << (1 << j) for j in range(2*v)]
    return [(bits[2*i], bits[2*i+1]) for i in range(v)]

def census(v, limit):
    # Exhaustive semantic DP. Each larger term uses only minimal subterms
    # because replacing an equivalent child preserves the parent.
    levels = [[], planes(v)]
    best = dict.fromkeys(levels[1], 1)
    for size in range(2, limit+1):
        new = {(n,p) for p,n in levels[-1]}
        for i in range(1, (size-1)//2+1):
            j = size-1-i
            pairs = (combinations_with_replacement(levels[i],2) if i==j
                     else product(levels[i],levels[j]))
            for (p,n),(q,m) in pairs:
                new.add((p&q,n|m))
                new.add((p|q,n&m))
        new.difference_update(best)
        levels.append(list(new))
        best.update(dict.fromkeys(new, size))
    return best

def support(pair, v):
    # Detect changes when flipping either bit of one atom, on either plane.
    return tuple(i for i, columns in enumerate(planes(v))
                 if any(((f >> (1 << (2*i+b))) ^ f) & ~col
                        for b,col in enumerate(columns) for f in pair))

@lru_cache(None)
def positions(active):
    return tuple(sum(((x >> (2*j)) & 3) << (2*i)
                     for j,i in enumerate(active)) for x in range(4**len(active)))

def project(pair, active):
    return tuple(sum(((f >> source) & 1) << dest
                     for dest,source in enumerate(positions(active))) for f in pair)

def check(v=5, target_size=10, bounds=(6,8)):
    reference = census(v, target_size)
    costs = {k:census(k,max(bounds)) for k in range(1,(max(bounds)+1)//2+1)}
    result = {d:dict(hits=0,misses=0,mismatches=0) for d in bounds}
    histogram = {}
    for pair, true_size in reference.items():
        active = support(pair,v)
        k=len(active)
        if not 1 <= k <= (true_size+1)//2:
            raise AssertionError("support bound")
        histogram[k]=histogram.get(k,0)+1
        for d in bounds:
            lookup = None
            if k <= (d+1)//2:
                val = costs[k].get(project(pair,active))
                if val is not None and val <= d:
                    lookup=val
            result[d]["misses" if lookup is None else "hits"]+=1
            result[d]["mismatches"]+=int(lookup != (true_size if true_size<=d else None))
    if any(row["mismatches"] for row in result.values()):
        raise AssertionError(result)
    # Syntactic support alone would miss this simplification.
    p,n=planes(v)[0]
    for q,m in planes(v)[1:]:
        p,n=p & (p|q), n | (n&m)
    if support((p,n),v)!=(0,) or project((p,n),(0,))!=planes(1)[0]:
        raise AssertionError("absorption")
    return dict(ambient=v, max_tree_size=target_size, distinct_classes=len(reference),
                by_essential_atoms=histogram, local_vs_global=result,
                absorption={"written_atoms":v,"essential_atoms":1,"minimum_size":1})
if __name__ == "__main__":
    print(json.dumps(check(), indent=2))
