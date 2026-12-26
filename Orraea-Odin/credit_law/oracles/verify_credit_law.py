"""Independent Python evaluator adapted from the supplied CREDIT Pass II."""
import sys, json, hashlib, struct, random, itertools
from pathlib import Path
class CreditLawPass2Kernels:
    """Pure Zero-Float, Zero-Division Gen-2 Pass II Hybrid CREDIT Engine."""

    GRAM_C0_HALFSPACE = 0
    GRAM_C1_INTERVAL  = 1
    GRAM_C2_PARITY    = 2

    BND_B0_AXIS    = 0
    BND_B1_OBLIQUE = 1

    MODE_SWITCH   = 0
    MODE_ADD      = 1
    MODE_CHAIN_AB = 2
    MODE_CHAIN_BA = 3

    FAULT_NONE_NOISE = 0
    FAULT_LAW_A      = 1
    FAULT_LAW_B      = 2
    FAULT_BOUNDARY   = 3
    FAULT_WIRE_ORDER = 4
    FAULT_CONTESTED  = 5
    FAULT_NON_INVERT = 6
    FAULT_COMPOUND   = 7
    FAULT_SATURATED  = 8

    BELNAP_UNKNOWN   = 0
    BELNAP_TRUE      = 1
    BELNAP_FALSE     = 2
    BELNAP_CONTESTED = 3

    STAGE_XOR_ADD = 0  # ((x ^ p1) + p2) & 255
    STAGE_ROT_ADD = 1  # (rotl8(x, p1) + p2) & 255
    STAGE_MUL_XOR = 2  # (((x * p1) + p2) & 255) ^ p3
    STAGE_NIB_ADD = 3  # (nibswap8(x) + p1) & 255
    STAGE_CLAMP   = 4  # (x - p1) if x >= p1 else 0  (piecewise-invertible on output > 0!)

    ODD_INV_TABLE = (
        (1, 1), (3, 171), (5, 205), (7, 183),
        (9, 57), (11, 163), (13, 197), (15, 239),
    )

    @staticmethod
    def iabs(x: int) -> int:
        return x if x >= 0 else -x

    @staticmethod
    def eval_law(law: tuple[int, ...], x0: int, x1: int, ctx: int) -> int:
        K = CreditLawPass2Kernels
        g = law[0]
        if g == K.GRAM_C0_HALFSPACE:
            xv = x0 if law[1] == 0 else x1
            cond = (xv < law[3]) if law[2] == 1 else (xv >= law[3])
            return (law[4] * xv + law[5]) if cond else 0
        if g == K.GRAM_C1_INTERVAL:
            xv = x0 if law[1] == 0 else x1
            return law[4] if (law[2] <= xv < law[3]) else 0
        xv = x0 if law[1] == 0 else x1
        par = (ctx & law[2]).bit_count() & 1
        return (law[4] * xv + law[5]) if (par == law[3]) else 0

    @staticmethod
    def eval_bnd(bnd: tuple[int, ...], x0: int, x1: int) -> int:
        K = CreditLawPass2Kernels
        if bnd[0] == K.BND_B0_AXIS:
            xv = x0 if bnd[1] == 0 else x1
            return (bnd[3] - 1 - xv) if bnd[2] == 1 else (xv - bnd[3])
        return bnd[1] * x0 + bnd[2] * x1 - bnd[3]

    @staticmethod
    def eval_graph(
        law_A: tuple[int, ...], law_B: tuple[int, ...], bnd: tuple[int, ...], mode: int,
        x0: int, x1: int, ctx: int,
    ) -> int:
        K = CreditLawPass2Kernels
        if mode == K.MODE_SWITCH:
            return K.eval_law(law_B, x0, x1, ctx) if K.eval_bnd(bnd, x0, x1) >= 0 else K.eval_law(law_A, x0, x1, ctx)
        if mode == K.MODE_ADD:
            return K.eval_law(law_A, x0, x1, ctx) + K.eval_law(law_B, x0, x1, ctx)
        if mode == K.MODE_CHAIN_AB:
            return K.eval_law(law_B, K.eval_law(law_A, x0, x1, ctx), x1, ctx)
        return K.eval_law(law_A, K.eval_law(law_B, x0, x1, ctx), x1, ctx)

    @staticmethod
    def eval_graph_l1(
        law_A: tuple[int, ...], law_B: tuple[int, ...], bnd: tuple[int, ...], mode: int,
        xs0: list[int], xs1: list[int], ctxs: list[int], ys: list[int], idxs: list[int],
    ) -> int:
        K = CreditLawPass2Kernels
        tot = 0
        for i in idxs:
            tot += K.iabs(ys[i] - K.eval_graph(law_A, law_B, bnd, mode, xs0[i], xs1[i], ctxs[i]))
        return tot

    # =========================================================================
    # =========================================================================
    @staticmethod
    def rotl8(x: int, r: int) -> int:
        x &= 255; r &= 7
        return ((x << r) | (x >> (8 - r))) & 255 if r > 0 else x

    @staticmethod
    def rotr8(x: int, r: int) -> int:
        x &= 255; r &= 7
        return ((x >> r) | (x << (8 - r))) & 255 if r > 0 else x

    @staticmethod
    def nibswap8(x: int) -> int:
        x &= 255
        return ((x >> 4) | ((x & 15) << 4)) & 255

    @staticmethod
    def odd_inv_mod256(m: int) -> int:
        for a, ai in CreditLawPass2Kernels.ODD_INV_TABLE:
            if a == m:
                return ai
        return 0

    @staticmethod
    def rev_stage_fwd(stage: tuple[int, int, int, int], x: int) -> int:
        K = CreditLawPass2Kernels
        x &= 255
        sk = stage[0]
        if sk == K.STAGE_XOR_ADD: return ((x ^ stage[1]) + stage[2]) & 255
        if sk == K.STAGE_ROT_ADD: return (K.rotl8(x, stage[1]) + stage[2]) & 255
        if sk == K.STAGE_MUL_XOR: return (((x * stage[1]) + stage[2]) & 255) ^ stage[3]
        if sk == K.STAGE_NIB_ADD: return (K.nibswap8(x) + stage[1]) & 255
        return (x - stage[1]) if x >= stage[1] else 0

    @staticmethod
    def rev_stage_inv(stage: tuple[int, int, int, int], y: int) -> tuple[bool, int]:
        K = CreditLawPass2Kernels
        y &= 255
        sk = stage[0]
        if sk == K.STAGE_XOR_ADD: return True, ((y - stage[2]) & 255) ^ stage[1]
        if sk == K.STAGE_ROT_ADD: return True, K.rotr8((y - stage[2]) & 255, stage[1])
        if sk == K.STAGE_MUL_XOR:
            mi = K.odd_inv_mod256(stage[1])
            return (False, 0) if mi == 0 else (True, ((((y ^ stage[3]) - stage[2]) & 255) * mi) & 255)
        if sk == K.STAGE_NIB_ADD: return True, K.nibswap8((y - stage[1]) & 255)
        # STAGE_CLAMP: piecewise-invertible ONLY when y > 0 (active branch `x = y + th <= 255`)!
        if y > 0 and (y + stage[1]) <= 255:
            return True, (y + stage[1])
        return False, 0

    @staticmethod
    def eval_pipeline(stages: list[tuple[int, int, int, int]], x: int) -> int:
        K = CreditLawPass2Kernels
        cur = x & 255
        for st in stages:
            cur = K.rev_stage_fwd(st, cur)
        return cur

def gen_a004_noise(fam_name: str, rr: random.Random, xs0: list[int], ctxs: list[int]) -> list[int]:
    N = len(xs0)
    if fam_name == "TINY":     return [rr.randint(-1, 1) for _ in range(N)]
    if fam_name == "RARE":     return [(rr.choice((-50, 50)) if rr.randrange(10) == 0 else 0) for _ in range(N)]
    if fam_name == "BURST":    return [(rr.choice((-25, 25)) if (ctxs[i] & 15) < 4 else rr.randint(-1, 1)) for i in range(N)]
    if fam_name == "OFTEN":    return [(rr.choice((-50, 50)) if rr.randrange(10) < 3 else 0) for _ in range(N)]
    if fam_name == "GROWS":    return [rr.randint(-abs(xs0[i]), abs(xs0[i])) for i in range(N)]
    if fam_name == "BELL":     return [sum(rr.randint(-2, 2) for _ in range(4)) for _ in range(N)]
    if fam_name == "WIDE":     return [rr.randint(-8, 8) for _ in range(N)]
    if fam_name == "ONE_SIDE": return [(50 if rr.randrange(5) == 0 else rr.randint(-2, 2)) for _ in range(N)]
    raise ValueError(fam_name)

K=CreditLawPass2Kernels
base=Path(sys.argv[1])
rng=random.Random(20261225)
xs=[rng.randint(-8,8) for _ in range(128)]
ys=[rng.randint(-8,8) for _ in range(128)]
ctx=[rng.randrange(16) for _ in xs]
families="TINY RARE BURST OFTEN GROWS BELL WIDE ONE_SIDE".split()
noise=[gen_a004_noise(f,random.Random(71000+i*100+s),xs,ctx) for i,f in enumerate(families) for s in range(10)]
flips=[]
for pct in (20,30):
    for stage in (0,2,4):
        rr=random.Random(61000+pct*10+stage)
        delta=[0]*40
        for i in rr.sample(range(40),8 if pct==20 else 12):delta[i]=rr.randint(1,255)
        flips.append(delta)
randoms=[]
for seed in range(20):
    rr=random.Random(81000+seed)
    randoms.append([rr.randrange(256) for _ in range(40)])
fixture=bytes(n&255 for row in [xs,ys,ctx,*noise,*flips,*randoms] for n in row)
if '--fixtures' in sys.argv:
    for run in ('run1','run2'):(base/run/'inputs.bin').write_bytes(fixture)
    sys.exit(0)

assert __debug__ and (base/'inputs.bin').read_bytes()==fixture
data=json.loads((base/'credit_law_run_raw.json').read_bytes())
raw=(base/'credit_law_snapshot.bin').read_bytes()
assert hashlib.sha256(raw[:-32]).digest()==raw[-32:]
rows=list(struct.iter_unpack('<QQqqQQBBBBBBHII',raw[:-32]))
assert len(rows)==285
h=0
for i,r in enumerate(rows):
    for j,v in enumerate(struct.unpack_from('<8Q',raw,64*i)):
        z=h^(0 if j==5 else v)
        h=(((z<<23)|(z>>41))*0x9e3779b97f4a7c15)&((1<<64)-1)
    assert r[4]==i+1 and r[5]==h
assert data["diagnoses"]==[[r[6],r[7],r[8],r[0],r[1],r[2],r[3],r[10]] for r in rows[1:7]+rows[247:]]
assert h==data['root'] and data['warm_allocs']==0

# Independent permutation definition of scaled credit.
scores=[0]*4
for order in itertools.permutations(range(4)):
    for i in range(8):
        a,b=i+1,2*i+1
        e=a+b
        for k in order:
            nxt=e-[a,b,-a,0][k]
            scores[k]+=abs(e)-abs(nxt)
            e=nxt
assert data['phi']==scores and sum(scores)==rows[0][2]==24*rows[0][3]==rows[0][0]
assert [r[6] for r in rows[1:7]]==[1,2,3,4,5,7]
assert rows[5][7]==3 and rows[5][1]==6 and rows[6][0]==10 and rows[6][3]==0

def outputs(g):
    return [K.eval_graph(*g,*p) for p in zip(xs,ys,ctx)]
g=((0,0,0,-9,3,4),(0,0,0,-9,-3,-2),(1,1,1,2),0)
orig=outputs(g)
groups=[]
for k in range(4):
    if k<2: opts=[g[k][:4]+(m,b) for m in range(-5,6) for b in range(-8,9)]
    elif k==2: opts=[g[k][:3]+(th,) for th in range(-10,11)]
    else: opts=list(range(4))
    groups.append([orig]+[outputs(g[:k]+(o,)+g[k+1:]) for o in opts])

def decision(y):
    def loss(p):return sum(abs(a-b) for a,b in zip(y[::2],p[::2]))
    base_err=sum(abs(a-b) for a,b in zip(y[1::2],orig[1::2]))
    candidates=[]
    for k,opts in enumerate(groups,1):
        q=min(opts,key=loss)
        d=[abs(t-a)-abs(t-b) for t,a,b in zip(y,orig,q)]
        wins=[v for v in d[1::2] if v>0]
        losses=[-v for v in d[1::2] if v<0]
        n,s=len(wins)+len(losses),len(wins)-len(losses)
        strong=n>=5 and (not losses or s*s>=16*n)
        sparse=len(wins)>=3 and 128*sum(d)>=6*(base_err+loss(orig))
        if s>0 and sum(wins)>2*sum(losses) and (strong or sparse):
            candidates.append((base_err-sum(d[1::2]),k))
    candidates.sort()
    if not candidates:return 0,base_err,base_err
    if len(candidates)>1 and candidates[0][0]==candidates[1][0]:return 5,base_err,base_err
    return candidates[0][1],base_err,candidates[0][0]

faults=[orig,outputs(((0,0,0,-9,5,-2),)+g[1:]),outputs(g[:2]+((1,1,1,5),0))]
stats=[[0]*3 for _ in families]
for i,nz in enumerate(noise):
    for j,target in enumerate(faults):
        r=rows[7+i*3+j]
        expected=decision([a+b for a,b in zip(target,nz)])
        assert expected==(r[6],r[2],r[3]),(i,j,expected,r)
        stats[i//10][j]+=int(r[6]!=0 if j==0 else r[6]==(1 if j==1 else 3))
assert stats==data['noise']
# Derive the four clean single-fault scores from the evaluator.
for i,obs in enumerate((faults[1],outputs((g[0],(0,0,0,-9,2,5),*g[2:])),faults[2],outputs(g[:3]+(1,))),1):
    assert decision(obs)==(i,rows[i][2],0)
compound=outputs(((0,0,0,-9,5,-2),g[1],(1,1,1,5),0))
assert rows[6][2]==sum(abs(a-b) for a,b in zip(compound[1::2],orig[1::2]))
alias=(g[0],g[0],g[2],1)
obs=outputs(((0,0,0,-9,3,5),*alias[1:]))
assert obs==outputs((g[0],(0,0,0,-9,3,5),g[2],1)) and obs!=outputs(alias)
assert len(noise)==80
clean=[[2,5,17,90],[1,3,41,0],[0,163,19,0],[3,73,0,0],[2,3,11,60],[1,5,88,0]]
hybrid=clean[:2]+[[4,100,0,0],[0,51,27,0],[3,55,0,0]]
edits=[[(0,3,195)],[(2,2,111)],[(4,3,153)]]*2+[[(1,2,199),(4,3,231)],[(0,3,238)],[(2,1,140)],[(4,1,199)]]
assert len(data['repairs'])==11
for i,(patch,q) in enumerate(zip(edits,data['repairs'][1:])):
    target=[s[:] for s in (clean if i<7 else hybrid)]
    for stage,field,value in patch:target[stage][field]=value
    assert q==target
    assert all(K.eval_pipeline(q,x)==K.eval_pipeline(target,x) for x in range(256))
    if i<6:
        r=rows[247+i]
        assert r[8]==patch[0][0] and r[7]==1 and r[1]==(32 if i<3 else 28)
# Independently count active upstream points by enumerating suffix preimages.
for i in (7,8,9):
    q=data['repairs'][i+1]
    row=rows[256+2*(i-7)]
    assert row[8]==edits[i][0][0] and row[3]==0
    probes=[(11*j+3)&255 for j in range(64)]
    assert row[2]==sum(K.eval_pipeline(q,x)!=K.eval_pipeline(hybrid,x) for x in probes)
    if i==7:
        preimages=[K.eval_pipeline(hybrid[2:],x) for x in range(256)]
        assert row[1]==sum(preimages.count(K.eval_pipeline(q,x))==1 for x in probes)
assert rows[253][7]==0 and rows[254][0]==18
assert all(r[6:8]==(6,2) for r in rows[255:265:2])
assert all(r[6:8]==(8,0) and r[1]<8 for r in rows[262:265:2])
assert all(r[7]==0 for r in rows[-20:])
print(json.dumps(dict(records=len(rows),graph_noise_decisions=240,exhaustive_bytes=2560,permutations=24,mismatches=0)))


