import hashlib, itertools, json, math, random
from collections import deque
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
RESULT=ROOT/'results'/'PE-18-INDEPENDENT-PARITY-REPORT-V01.json'

def sha(b): return hashlib.sha256(b).hexdigest()

def closure_walk(edges,seeds):
    seen=set(seeds); q=deque(seeds)
    while q:
        for v in edges[q.popleft()]:
            if v not in seen: seen.add(v); q.append(v)
    return tuple(sorted(seen))

def closure_fixedpoint(edges,seeds):
    out=set(seeds)
    while True:
        more=set(out)
        for u in tuple(out): more.update(edges[u])
        if more==out: return tuple(sorted(out))
        out=more

def interval_blocks(offset,length,size,total):
    if offset<0 or length<0 or size<=0 or offset+length>total: raise ValueError
    if not length:return ()
    return tuple(range(offset//size,(offset+length-1)//size+1))

def byte_bitmap_blocks(intervals,size):
    seen=set()
    for start,length,total in intervals:
        if start+length>total: raise ValueError
        for p in range(start,start+length):
            seen.add(p//size)
    return tuple(sorted(seen))

def coalesce_greedy(blocks,b,setup):
    if not blocks:return ()
    out=[]; start=prev=blocks[0]
    for x in blocks[1:]:
        gap=x-prev-1
        if gap*b<=setup: prev=x
        else: out.append((start,prev+1)); start=prev=x
    out.append((start,prev+1))
    return tuple(out)

def coalesce_dp(blocks,b,setup):
    if not blocks:return 0
    n=len(blocks); dp=[0]*(n+1)
    for i in range(n-1,-1,-1):
        dp[i]=min(setup+b*(blocks[j-1]-blocks[i]+1)+dp[j] for j in range(i+1,n+1))
    return dp[0]

def run_cost(runs,b,setup): return len(runs)*setup+sum((e-s)*b for s,e in runs)

def balanced_partitions(items,cap):
    items=tuple(items)
    def rec(rem):
        if len(rem)==cap:
            yield (frozenset(rem),); return
        if not rem or len(rem)%cap:return
        anchor=rem[0]; rest=rem[1:]
        for tail in itertools.combinations(rest,cap-1):
            group=frozenset((anchor,*tail)); used=set(group); left=tuple(x for x in rem if x not in used)
            for suffix in rec(left): yield (group,*suffix)
    return list(rec(items))

def workload_cost(partition,requests):
    p={item:i for i,g in enumerate(partition) for item in g}
    return sum(len({p[i] for i in r}) for r in requests)

def pair_marginals(requests):
    out={}
    for r in requests:
        for a,b in itertools.combinations(sorted(set(r)),2): out[(a,b)]=out.get((a,b),0)+1
    return out

def parity_requests(odd):
    rows=[]
    for bits in itertools.product((0,1),repeat=3):
        if sum(bits)%2==int(odd): rows.append([2*j+bits[j] for j in range(3)]+[7])
    return rows

def hierarchy_frontier(selected,n):
    level={x for x in selected}; proofs=internal=0
    while n>1:
        parents={x//2 for x in level}
        internal+=len(parents)
        proofs+=sum(1 for p in parents if ((2*p in level) ^ (2*p+1 in level)))
        level=parents;n//=2
    return proofs,internal

def conditional_exact(worlds,obs,place,block_bytes=4,setup_bytes=1):
    full=(1<<len(worlds))-1; memo={}
    def enough(mask):
        a={worlds[i]['answer'] for i in range(len(worlds)) if mask>>i&1}
        return len(a)==1
    def weight(mask): return sum(worlds[i]['prior'] for i in range(len(worlds)) if mask>>i&1)
    def legal(j,mask,observed):
        req=obs[j].get('requires')
        if req is None:return True
        bit,val=req
        candidates=[k for k,o in enumerate(obs) if o['bit']==bit and observed>>k&1]
        return bool(candidates) and all(bool(worlds[i]['facts']>>bit&1)==val for i in range(len(worlds)) if mask>>i&1)
    def solve(mask,observed,opened):
        key=(mask,observed,opened)
        if key in memo:return memo[key]
        if enough(mask):return 0
        best=None
        for j,o in enumerate(obs):
            if observed>>j&1 or not legal(j,mask,observed):continue
            bit=1<<o['bit']; zero=sum(1<<i for i,w in enumerate(worlds) if mask>>i&1 and not(w['facts']&bit)); one=mask&~zero
            if not zero or not one:continue
            g=1<<o['group'];b=1<<(32+place[j]);inc=(0 if opened&g else setup_bytes)+(0 if opened&b else block_bytes)
            nobs=observed|1<<j; no=opened|g|b
            c=weight(mask)*inc+solve(zero,nobs,no)+solve(one,nobs,no)
            best=c if best is None else min(best,c)
        if best is None:raise ValueError('unresolved')
        memo[key]=best;return best
    numerator=solve(full,0,0);denom=sum(w['prior'] for w in worlds)
    return numerator,denom,len(memo)

def balanced_hierarchies(items):
    items=tuple(items)
    def rec(group):
        group=tuple(sorted(group)); n=len(group)
        if n==1:return [({'leaves':frozenset(group),'children':None},)]
        anchor=group[0]; rest=group[1:]; out=[]; half=n//2
        for tail in itertools.combinations(rest,half-1):
            left=tuple(sorted((anchor,*tail))); used=set(left); right=tuple(x for x in group if x not in used)
            for a in rec(left):
                for b in rec(right):
                    root={'leaves':frozenset(group),'children':(a[-1]['leaves'],b[-1]['leaves'])}
                    out.append(a+b+(root,))
        return out
    trees=rec(items)
    # Canonicalize by all internal clusters; the recursion is ordered and may emit equivalent child orders.
    unique={tuple(sorted(tuple(sorted(x['leaves'])) for x in t if x['children'] is not None)):t for t in trees}
    return list(unique.values())

def hierarchy_controls():
    trees=balanced_hierarchies(range(8)); assert len(trees)==315
    occupancy_checks=0
    for tree in trees:
        nodes={x['leaves']:x for x in tree}; internal=[x['leaves'] for x in tree if x['children'] is not None]
        for mask in range(1,1<<8):
            selected={i for i in range(8) if mask>>i&1}; k=len(selected); proof=0; hcount=0
            for node in internal:
                l,r=nodes[node]['children']
                left=bool(l & selected); right=bool(r & selected)
                hcount+=int(left or right)
                proof+=int(left ^ right)
            level_counts={2:0,4:0}
            for node in internal:
                if len(node) in level_counts and node&selected:level_counts[len(node)]+=1
            a1=sum(1 for node in internal if len(node)==2 and node&selected)
            a2=sum(1 for node in internal if len(node)==4 and node&selected)
            a3=int(bool(selected))
            assert proof==1+hcount-k
            assert hcount==a1+a2+a3
            occupancy_checks+=1
    rng=random.Random(2026121417); workloads=[]
    for _ in range(96):
        qs=[]
        for _ in range(24):
            k=rng.randint(2,6); qs.append((set(rng.sample(range(8),k)),rng.randint(1,4)))
        workloads.append(qs)
    vectors=[]
    for tree in trees:
        internal=[x['leaves'] for x in tree if x['children'] is not None]
        sizes={2:[x for x in internal if len(x)==2],4:[x for x in internal if len(x)==4]}
        costs=[]
        for size in (2,4):
            costs.append(sum(len([node for node in sizes[size] if node&req])*weight for qs in workloads for req,weight in qs))
        vectors.append(tuple(costs))
    m2=min(v[0] for v in vectors);m4=min(v[1] for v in vectors);joint=min(a+b for a,b in vectors)
    pareto=[v for v in set(vectors) if not any((x<=v[0] and y<=v[1] and (x<v[0] or y<v[1])) for x,y in vectors)]
    incompatible=sum(1 for qs in workloads if True for _ in [0])
    return {'hierarchies':len(trees),'frontier_identity_checks':occupancy_checks,'workloads':len(workloads),'queries_per_workload':24,'level2_min':m2,'level4_min':m4,'separately_optimal_levels_share_hierarchy':any(a==m2 and b==m4 for a,b in vectors),'pareto_points':len(pareto),'joint_over_unattainable_independent_minimum_ratio':joint/(m2+m4)}

def grid_controls():
    def pages(order,cap,items):
        slot={x:i for i,x in enumerate(order)};return len({slot[x]//cap for x in items})
    row_order=list(range(256));col_order=[r*16+c for c in range(16) for r in range(16)];tile_order=[r*16+c for tr in range(0,16,4) for tc in range(0,16,4) for r in range(tr,tr+4) for c in range(tc,tc+4)]
    rows=[list(range(r*16,(r+1)*16)) for r in range(16)];cols=[[r*16+c for r in range(16)] for c in range(16)]
    layouts={'row':row_order,'column':col_order,'tile4x4':tile_order};out={}
    for name,order in layouts.items():out[name]={'mean_row_touches':sum(pages(order,16,q) for q in rows)/16,'mean_column_touches':sum(pages(order,16,q) for q in cols)/16}
    aligned_tilings=[]
    for height in (1,2,4,8,16):
        width=16//height
        row_pages=16//width
        column_pages=16//height
        aligned_tilings.append({'tile_height':height,'tile_width':width,'row_update_pages':row_pages,'column_read_pages':column_pages,'equal_weight_total':row_pages+column_pages})
    best=min(x['equal_weight_total'] for x in aligned_tilings)
    return {'layouts':out,'aligned_rectangular_tilings':aligned_tilings,'equal_weight_optimal_tilings':[x for x in aligned_tilings if x['equal_weight_total']==best],'class_scope':'all aligned rectangular factorizations of 16 cells per page; not unrestricted 256-object partition enumeration'}


def main():
    m=json.loads((ROOT/'PE-02-POPULATION-MANIFEST-V01.json').read_text())
    popchecks=[]
    for p in m['populations']:
        b=(ROOT/p['path']).read_bytes()
        assert sha(b)==p['sha256'] and len(b)==p['bytes']
        data=json.loads(b);assert len(data['requests'])==p['requests'] and data['objects']==p['objects']
        popchecks.append({'population':p['population'],'objects':p['objects'],'requests':len(data['requests']),'bytes':len(b),'sha256':sha(b),'verified':True})
    m2bytes=(ROOT/'PE-02-POPULATION-MANIFEST-V02.json').read_bytes()
    m2=json.loads(m2bytes)
    assert m2['parent_manifest_sha256']==sha((ROOT/'PE-02-POPULATION-MANIFEST-V01.json').read_bytes())
    for p in m2['populations']:
        b=(ROOT/p['path']).read_bytes()
        assert sha(b)==p['sha256'] and len(b)==p['bytes']
        data=json.loads(b);assert len(data['requests'])==p['requests'] and data['objects']==p['objects']
        popchecks.append({'population':p['population'],'objects':p['objects'],'requests':len(data['requests']),'bytes':len(b),'sha256':sha(b),'verified':True})
    rng=random.Random(2026121311); closure_cases=0
    for n in range(1,65):
        edges=[[] for _ in range(n)]
        for a in range(n):
            for b in range(a+1,n):
                if rng.randrange(19)==0:edges[a].append(b)
        for _ in range(12):
            seeds=sorted(set(rng.randrange(n) for _ in range(1+rng.randrange(min(4,n)))))
            assert closure_walk(edges,seeds)==closure_fixedpoint(edges,seeds);closure_cases+=1
    footprint_checks=0
    for size in (16,64,256,1024):
        for offset in range(0,5000,7):
            for length in (0,1,3,15,64,257):
                total=offset+length+size*4
                a=interval_blocks(offset,length,size,total)
                b=byte_bitmap_blocks([(offset,length,total)],size)
                assert a==b;footprint_checks+=1
    coalesce_checks=0
    for bits in range(1<<10):
        blocks=[i for i in range(10) if bits>>i&1]
        for setup in (0,1,8,16,32,64,128):
            runs=coalesce_greedy(blocks,16,setup)
            assert run_cost(runs,16,setup)==coalesce_dp(blocks,16,setup)
            coalesce_checks+=1
    ev,od=parity_requests(False),parity_requests(True)
    assert pair_marginals(ev)==pair_marginals(od)
    parts=balanced_partitions(range(8),4);assert len(parts)==35
    opt_e={tuple(sorted(tuple(sorted(g)) for g in p)) for p in parts if workload_cost(p,ev)==min(workload_cost(q,ev) for q in parts)}
    opt_o={tuple(sorted(tuple(sorted(g)) for g in p)) for p in parts if workload_cost(p,od)==min(workload_cost(q,od) for q in parts)}
    assert opt_e.isdisjoint(opt_o)
    adversarial=({'name':'even','requests':ev,'optima':len(opt_e),'cost':min(workload_cost(p,ev) for p in parts)}, {'name':'odd','requests':od,'optima':len(opt_o),'cost':min(workload_cost(p,od) for p in parts)})
    layout=(frozenset((1,3,5,7)),frozenset((0,2,4,6)))
    layout_cost={'even':workload_cost(layout,ev)/len(ev),'odd':workload_cost(layout,od)/len(od)}
    assert layout_cost['even']==2 and layout_cost['odd']==1.75
    hp,hi=hierarchy_frontier((0,1,2,3,8,9),16);assert hi==8 and hp==3
    worlds=[{'prior':1,'answer':0,'facts':0},{'prior':1,'answer':0,'facts':1},{'prior':1,'answer':1,'facts':2},{'prior':1,'answer':1,'facts':3}]
    obs=[{'bit':0,'group':0},{'bit':1,'group':1,'requires':(0,False)},{'bit':1,'group':1,'requires':(0,True)}]
    policy=conditional_exact(worlds,obs,[0,1,1])
    hierarchy=hierarchy_controls(); grid=grid_controls()
    placements=[]
    for assignment in itertools.product((0,1),repeat=3):
        if assignment.count(0)==2:
            placements.append((assignment,conditional_exact(worlds,obs,assignment)))
    best=min(placements,key=lambda x:x[1][0])
    result={'schema':'abyss.physical_eye.independent_parity.v1','campaign':'abyss-physical-eye-01-v01','population_checks':popchecks,'closure_pair_checks':closure_cases,'record_to_block_checks':footprint_checks,'coalescing_subset_price_checks':coalesce_checks,'flat_partitions_n8_b4':len(parts),'pairwise_parity_marginals_equal':True,'even_placement_optima':len(opt_e),'odd_placement_optima':len(opt_o),'parity_layout_costs':layout_cost,'hierarchy_example':{'proof_nodes':hp,'internal_hashes':hi},'conditional_policy':{'fixed_placement_numerator_denominator_states':policy,'joint_optimum':{'placement':list(best[0]),'numerator_denominator_states':best[1]}},'hierarchy_atlas':hierarchy,'read_update_grid':grid}
    RESULT.write_text(json.dumps(result,indent=2,sort_keys=True)+'\n',encoding='utf-8')
    print(json.dumps(result,indent=2,sort_keys=True))

if __name__=='__main__':main()
