"""Independent checker: the rule again from the README, seen from each cell instead of each family, and the exact figures from
linear algebra. Also runs the page's own script on the same damaged sheets.
Usage: python -I -B verify_kintsugi_fano.py RUN_DIR"""
import itertools, json, pathlib, subprocess, sys
import numpy as np

run = pathlib.Path(sys.argv[1])
here = pathlib.Path(__file__).resolve().parent.parent
facts = json.loads((run / "run.json").read_text())["facts"]
bad = []


def same(name, mine, theirs):
    if mine != theirs:
        bad.append(name)
        print("DIFFERS", name, mine, theirs)


SEAT = [(26, 22), (14, 30), (3, 12), (25, 10), (24, 0), (15, 20), (4, 2)]
SUMS = ["r", "g", "b", "rg", "gb", "rgb", "rb"]  # which colours are added up in each member
N = 32
TRIPLES = [t for t in itertools.combinations(range(7), 3) if not set(SUMS[t[0]]) ^ set(SUMS[t[1]]) ^ set(SUMS[t[2]])]
assert len(TRIPLES) == 7 and all(sum({i, j} <= set(t) for t in TRIPLES) == 1 for i, j in itertools.combinations(range(7), 2))


def rank(left):
    rows, r = [sum(1 << "rgb".index(c) for c in SUMS[i]) for i in left], 0
    for bit in (1, 2, 4):
        p = next((x for x in rows if x & bit), None)
        if p is not None:
            rows = [x ^ p if x & bit else x for x in rows if x is not p]
            r += 1
    return r


BACK = {g: rank([i for i in range(7) if i not in g]) == 3 for n in range(8) for g in itertools.combinations(range(7), n)}
same("families back", [sum(BACK[g] for g in itertools.combinations(range(7), n)) for n in range(8)], facts["families_back_of_lost_0_to_7"])


def hole(w, h):
    lost = [tuple(i for i, (x, y) in enumerate(SEAT) if (fx + x) % N < w and (fy + y) % N < h) for fx in range(N) for fy in range(N)]
    return [sum(not BACK[g] for g in lost), max(map(len, lost))]


for k in range(1, 25):
    same(f"hole {k}", hole(k, k), facts[f"hole_{k}_lost_families_and_most_members"])
same("widest", [max([w for w in range(1, N + 1) if hole(w, h)[0] == 0], default=0) for h in (1, 12, 13, 14, 15, 22, 23, 32)],
     [facts["widest_hole_by_height"][h - 1] for h in (1, 12, 13, 14, 15, 22, 23, 32)])
# Whatever is stored, what is left has to hold the picture: 7 bytes a cell kept, 3 bytes a cell wanted.
limit = max(k for k in range(1, N) if 7 * (N * N - k * k) >= 3 * N * N)

# --- the rule, seen from a cell: for each of its numbers three lines, each with two far cells ----------------------------
cy, cx = np.divmod(np.arange(N * N), N)
FAR = np.zeros((N * N, 7, 3, 2), int)
WHO = np.zeros((7, 3, 2), int)
for i in range(7):
    for l, t in enumerate(t for t in TRIPLES if i in t):
        for k, j in enumerate(x for x in t if x != i):
            WHO[i, l, k] = j
            FAR[:, i, l, k] = (cy - SEAT[i][1] + SEAT[j][1]) % N * N + (cx - SEAT[i][0] + SEAT[j][0]) % N
NONE = -1


def heard(s):
    """What each line says about each number, or NONE."""
    a, b = (s[FAR[..., k], WHO[None, ..., k]] for k in (0, 1))
    return np.where((a == NONE) | (b == NONE), NONE, a ^ b)


def heal(s):
    s = s.copy()
    for _ in range(12):
        old = s.copy()
        for bar in (7, 5, 3, 1):
            say = heard(s)
            known = (say != NONE) & (s[..., None] != NONE)
            yes = (known & (say == s[..., None])).any(-1)
            no = known.any(-1) & ~yes
            s[no.sum(1) - yes.sum(1) >= bar] = NONE
        votes = np.concatenate([s[..., None], heard(s)], -1)
        count = ((votes[..., None] == votes[..., None, :]) & (votes[..., None] != NONE)).sum(-1)
        most = count.max(-1)
        lead = np.where(count == most[..., None], votes, NONE)
        winner = lead.max(-1)
        split = ((lead != NONE) & (lead != winner[..., None])).any(-1)
        s = np.where((most > 0) & ~split, winner, s)
        if (s == old).all():
            break
    return s


def sheet(raw):
    c = np.frombuffer(raw, np.uint8).reshape(N * N, 8).astype(int)
    return np.where(c[:, 7:] >> np.arange(7) & 1, NONE, c[:, :7])


data, size = (run / "cases.bin").read_bytes(), N * N * 8
cases = len(data) // (3 * size)
back = moved = 0
for n in range(cases):
    whole, hurt, after = (sheet(data[(3 * n + k) * size:][:size]) for k in range(3))
    for i, name in enumerate(SUMS):  # the notes are the sums they should be
        want = 0
        for c in name:
            j = "rgb".index(c)
            want = want ^ whole[(cy - SEAT[i][1] + SEAT[j][1]) % N * N + (cx - SEAT[i][0] + SEAT[j][0]) % N, j]
        same(f"notes {n} {i}", bool((want == whole[:, i]).all()), True)
    mine = heal(hurt)
    same(f"case {n}", bool((mine == after).all()), True)
    back += bool((after == whole).all())
    moved += bool((hurt != whole).any())
same("cases are damaged", moved, cases)
if not 0 < back < cases:
    bad.append("cases too easy or too hard")

js = r"""
const fs=require('fs'),html=fs.readFileSync(process.argv[2],'utf8'),d=fs.readFileSync(process.argv[3])
const src=html.match(/\/\/ RULE-BEGIN([\s\S]*?)\/\/ RULE-END/)[1]
const R=new Function(src+';return {heal,draw,N}')()
const S=8192;let bad=0,n=0
const read=o=>{const v=new Int16Array(7168);for(let c=0;c<1024;c++)for(let i=0;i<7;i++)v[c*7+i]=d[o+c*8+7]>>i&1?-1:d[o+c*8+i];return v}
for(let o=0;o<d.length;o+=3*S,n++){const w=read(o),h=read(o+S),a=read(o+2*S);R.heal(h);if(h.some((x,i)=>x!==a[i]))bad++
 const p=new Uint8Array(3072);for(let c=0;c<1024;c++)for(let i=0;i<3;i++)p[c*3+i]=w[c*7+i];if(R.draw(p).some((x,i)=>x!==w[i]))bad++}
console.log(n,bad)
"""
got = subprocess.run(["node", "-", str(here / "demo" / "kintsugi-fano.html"), str(run / "cases.bin")], input=js, capture_output=True, text=True)
same("page", got.stdout.split(), [str(cases), "0"])
if got.returncode:
    print(got.stderr[-600:])
print(f"CHECKED cases={cases} healed={back} page_cases={cases} no_scheme_beats_hole={limit} DIFFERENCES={len(bad)}")
sys.exit(bool(bad))
