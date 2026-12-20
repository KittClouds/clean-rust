"""Typed graph world models.

build_graph(batch): the typed tokens are scattered into a dense relational structure over nodes = entities (<=40) + reified gate nodes (<=4):
  Rel [B,M,M,T]  directed typed relations: facts (AT, CONNECTED, HOLDS, CONTAINS, BLOCKED), declared-complete edge slots (BLOCKED, CONNECTED),
                 goal relations (AT, HOLDS, CONTAINS), gate hyper-edge links (gate->src, gate->dst, gate->cond entity) and the gated edge src->dst
  Node features [B,M,F]  state facts, declared state/location slots, goal state, scheduled observations, gate flag / condition.
Candidate / query arguments are POINTERS to entity nodes: the readout gathers their node states plus the typed edge state between argument pairs.

GraphWorld  : L unshared typed message-passing layers (rgcn = per-relation linear maps | attn = relation-biased attention).
RecurrentGraph : ONE shared layer iterated R times (random R in 1..4 in training, any R at evaluation), full backprop, no detach."""
import torch
import torch.nn as nn
import torch.nn.functional as F

from core import D_ID, Embedder, Heads
from data import MAX_ENT, ROLES

G_MAX = 4
M_NODES = MAX_ENT + G_MAX
T_REL = 14
F_NODE = 28
CH = {'AT': 0, 'CONNECTED': 1, 'HOLDS': 2, 'CONTAINS': 3, 'BLOCKED': 4, 'S_BLOCKED': 5, 'S_CONNECTED': 6, 'G_AT': 7, 'G_HOLDS': 8, 'G_CONTAINS': 9,
      'GS': 10, 'GD': 11, 'GC': 12, 'GE': 13}
PRED_CH = {0: 0, 1: 1, 3: 2, 4: 3, 5: 4}
GOAL_CH = {0: 7, 3: 8, 4: 9}


def build_graph(b):
    kind, label, aux, ptr, num, mask = b['tok_kind'], b['tok_label'], b['tok_aux'], b['tok_ptr'], b['tok_num'], b['tok_mask']
    B, T = kind.shape
    dev = kind.device
    rel = torch.zeros(B, M_NODES, M_NODES, T_REL, device=dev)
    nf = torch.zeros(B, M_NODES, F_NODE, device=dev)
    p0, p1, p2 = ptr[..., 0], ptr[..., 1], ptr[..., 2]
    bi = torch.arange(B, device=dev)[:, None].expand(B, T)

    def put_rel(sel, chan, r, c):
        rel[bi[sel], r[sel], c[sel], chan[sel] if torch.is_tensor(chan) else chan] = 1.0

    pc = torch.full_like(label, -1)
    for lab, ch in PRED_CH.items():
        pc = torch.where((kind == 0) & (label == lab), torch.full_like(pc, ch), pc)
    pc = torch.where((kind == 1) & (label == 6), torch.full_like(pc, 5), pc)
    pc = torch.where((kind == 1) & (label == 7), torch.full_like(pc, 6), pc)
    for lab, ch in GOAL_CH.items():
        pc = torch.where((kind == 4) & (label == lab), torch.full_like(pc, ch), pc)
    sel = mask & (pc >= 0) & (p0 >= 0) & (p1 >= 0)
    put_rel(sel, pc, p0, p1)
    # gates: reified node row MAX_ENT + running gate index
    is_g = mask & (kind == 2)
    grow = MAX_ENT + (is_g.long().cumsum(1) - 1).clamp(0, G_MAX - 1)
    put_rel(is_g, CH['GS'], grow, p0)
    put_rel(is_g, CH['GD'], grow, p1)
    put_rel(is_g, CH['GC'], grow, p2)
    put_rel(is_g, CH['GE'], p0, p1)
    nf[bi[is_g], grow[is_g], 23] = 1.0
    nf[bi[is_g], grow[is_g], 24 + (aux[is_g] - 1).clamp(0, 3)] = 1.0
    # unary node features
    def put_nf(sel, col, rows):
        nf[bi[sel], rows[sel], col[sel] if torch.is_tensor(col) else col] = 1.0
    st = mask & (kind == 0) & (label == 2) & (aux >= 1) & (aux <= 4)
    put_nf(st, aux - 1, p0)
    put_nf(mask & (kind == 1) & (label == 8), 4, p0)
    sl = mask & (kind == 1) & (label == 9)
    put_nf(sl & (aux == 5), 5, p0)
    put_nf(sl & (aux == 6), 6, p0)
    gs = mask & (kind == 4) & (label == 2) & (aux >= 1) & (aux <= 4)
    put_nf(gs, 7 + aux - 1, p0)
    sc = mask & (kind == 3) & (aux >= 1) & (aux <= 4)
    put_nf(sc, 11 + aux - 1, p0)
    nf[bi[sc], p0[sc], 15 + (aux[sc] - 1) * 2] = num[..., 0][sc]
    nf[bi[sc], p0[sc], 16 + (aux[sc] - 1) * 2] = num[..., 1][sc]
    node_mask = torch.zeros(B, M_NODES, dtype=torch.bool, device=dev)
    ar = torch.arange(MAX_ENT, device=dev)[None]
    node_mask[:, :MAX_ENT] = ar < b['n_ent'][:, None]
    for g in range(G_MAX):
        node_mask[:, MAX_ENT + g] = (is_g.long().sum(1) > g)
    pol = torch.zeros(B, 9, 2, device=dev)
    pk = mask & (kind == 5)
    pol[bi[pk], (label[pk] - 12), :] = num[pk]
    return {'rel': rel, 'nf': nf, 'node_mask': node_mask, 'pol': pol}


class RGCNLayer(nn.Module):
    def __init__(self, d):
        super().__init__()
        self.w_out = nn.Parameter(torch.randn(T_REL, d, d) * d ** -0.5 * 0.5)
        self.w_in = nn.Parameter(torch.randn(T_REL, d, d) * d ** -0.5 * 0.5)
        self.upd = nn.Sequential(nn.Linear(3 * d, 2 * d), nn.GELU(), nn.Linear(2 * d, d))
        self.norm = nn.LayerNorm(d)

    def forward(self, h, rel, node_mask):
        ho = torch.einsum('bjd,tde->bjte', h, self.w_out)
        hi = torch.einsum('bjd,tde->bjte', h, self.w_in)
        out = torch.einsum('bijt,bjte->bie', rel, ho) / (1 + rel.sum((2, 3))[..., None]).sqrt()
        inn = torch.einsum('bjit,bjte->bie', rel, hi) / (1 + rel.sum((1, 3))[..., None]).sqrt()
        h = self.norm(h + self.upd(torch.cat([h, out, inn], -1)))
        return h * node_mask[..., None]


class AttnLayer(nn.Module):
    """relation-biased multi-head attention over all nodes (relation types add a per-head logit bias and a value offset, both directions)."""

    def __init__(self, d, heads=4):
        super().__init__()
        self.h, self.dh = heads, d // heads
        self.q, self.k, self.v = nn.Linear(d, d), nn.Linear(d, d), nn.Linear(d, d)
        self.bias_f = nn.Parameter(torch.zeros(T_REL, heads))
        self.bias_b = nn.Parameter(torch.zeros(T_REL, heads))
        self.val_f = nn.Parameter(torch.randn(T_REL, d) * 0.05)
        self.val_b = nn.Parameter(torch.randn(T_REL, d) * 0.05)
        self.o = nn.Linear(d, d)
        self.ffn = nn.Sequential(nn.Linear(d, 2 * d), nn.GELU(), nn.Linear(2 * d, d))
        self.n1, self.n2 = nn.LayerNorm(d), nn.LayerNorm(d)

    def forward(self, h, rel, node_mask):
        B, M, d = h.shape
        q = self.q(h).view(B, M, self.h, self.dh)
        k = self.k(h).view(B, M, self.h, self.dh)
        v = self.v(h).view(B, M, self.h, self.dh)
        logit = torch.einsum('bihd,bjhd->bhij', q, k) / self.dh ** 0.5
        logit = logit + torch.einsum('bijt,th->bhij', rel, self.bias_f) + torch.einsum('bjit,th->bhij', rel, self.bias_b)
        logit = logit.masked_fill(~node_mask[:, None, None, :], -1e9)
        att = logit.softmax(-1)
        rv = (torch.einsum('bijt,td->bijd', rel, self.val_f) + torch.einsum('bjit,td->bijd', rel, self.val_b)).view(B, M, M, self.h, self.dh)
        msg = torch.einsum('bhij,bjhd->bihd', att, v) + torch.einsum('bhij,bijhd->bihd', att, rv)
        h = self.n1(h + self.o(msg.reshape(B, M, d)))
        h = self.n2(h + self.ffn(h))
        return h * node_mask[..., None]


class GraphReadout(nn.Module):
    """Pointer readout: candidate/query representation from entity-node states at the argument pointers plus typed edge state between argument pairs."""

    def __init__(self, d):
        super().__init__()
        self.d = d
        self.role_lin = nn.Parameter(torch.randn(len(ROLES), d, d) * d ** -0.5)
        self.role_emb = nn.Embedding(len(ROLES), d)
        self.pair = nn.Sequential(nn.Linear(2 * d + 2 * T_REL + d + 2 * d, 2 * d), nn.GELU(), nn.Linear(2 * d, d))
        self.edge_gate = nn.Linear(d, d)
        self.qlin = nn.ModuleList([nn.Linear(d, d) for _ in range(3)])
        self.qpair = nn.Sequential(nn.Linear(2 * d + 2 * T_REL + d, 2 * d), nn.GELU(), nn.Linear(2 * d, d))
        self.pol = nn.Linear(2, d)
        self.out_c, self.out_q = nn.LayerNorm(d), nn.LayerNorm(d)

    def edge_state(self, h, rel):
        """reified gate nodes -> pairwise edge state E[b,s,d] = sum_g GS[g,s] GD[g,d] h_g."""
        gs, gd = rel[:, MAX_ENT:, :MAX_ENT, CH['GS']], rel[:, MAX_ENT:, :MAX_ENT, CH['GD']]
        return torch.einsum('bgs,bgd,bge->bsde', gs, gd, h[:, MAX_ENT:])

    def forward(self, b, emb, h, g, ids):
        rel = g['rel']
        E = self.edge_state(h, rel)
        B, C, J = b['c_ent'].shape
        ent = b['c_ent']
        idx = ent.clamp_min(0)
        hv = torch.gather(h, 1, idx.reshape(B, -1)[..., None].expand(-1, -1, self.d)).reshape(B, C, J, self.d) * (ent >= 0)[..., None]
        role = b['c_role'].clamp_min(0)
        proj = torch.einsum('bmd,rde->bmre', h, self.role_lin).reshape(B, -1, self.d)             # [B, M*9, d]: node state through each role map
        flat_idx = (idx * len(ROLES) + role).reshape(B, C * J)
        arg = torch.gather(proj, 1, flat_idx[..., None].expand(-1, -1, self.d)).reshape(B, C, J, self.d) * (ent >= 0)[..., None]
        arg = arg + self.role_emb(role) * (ent >= 0)[..., None]
        x = emb.ctype(b['c_type']) + arg.sum(2) + self.pol(torch.gather(g['pol'], 1, b['c_type'][..., None].expand(-1, -1, 2)))
        # pairwise argument edges (slot pairs of the sorted role list)
        pair_sum = 0
        for j in range(J):
            for k in range(j + 1, J):
                ej, ek = ent[..., j].clamp_min(0), ent[..., k].clamp_min(0)
                valid = ((ent[..., j] >= 0) & (ent[..., k] >= 0))[..., None]
                rf = rel[torch.arange(B, device=h.device)[:, None], ej, ek]              # [B,C,T]
                rb = rel[torch.arange(B, device=h.device)[:, None], ek, ej]
                es = E[torch.arange(B, device=h.device)[:, None], ej, ek]                # [B,C,d]
                inp = torch.cat([hv[:, :, j], hv[:, :, k], rf, rb, es, self.role_emb(role[..., j]), self.role_emb(role[..., k])], -1)
                pair_sum = pair_sum + self.pair(inp) * valid
        cand = self.out_c((x + pair_sum) * b['c_mask'][..., None])
        # queries
        q = b['q']
        qe = [q[..., 2].clamp_min(0), q[..., 3].clamp_min(0)]
        hq = [torch.gather(h, 1, e[..., None].expand(-1, -1, self.d)) * (q[..., 2 + i] >= 0)[..., None] for i, e in enumerate(qe)]
        bi = torch.arange(B, device=h.device)[:, None]
        rf, rb, es = rel[bi, qe[0], qe[1]], rel[bi, qe[1], qe[0]], E[bi, qe[0], qe[1]]
        qx = emb.qpred(q[..., 0].clamp_min(0)) + emb.qaux(q[..., 1].clamp_min(0)) + self.qlin[0](hq[0]) + self.qlin[1](hq[1])
        qx = qx + self.qpair(torch.cat([hq[0], hq[1], rf, rb, es], -1))
        return cand, self.out_q(qx * b['q_mask'][..., None])


class GraphBase(nn.Module):
    def __init__(self, d):
        super().__init__()
        self.emb = Embedder(d)
        self.node_in = nn.Linear(F_NODE, d)
        self.gate_emb = nn.Parameter(torch.randn(1, d) * 0.02)          # one shared gate-node embedding: gate rows are interchangeable (order carries no meaning)
        self.readout = GraphReadout(d)
        self.heads = Heads(d)

    def init_state(self, b, ids, g):
        ent, _ = self.emb.entities(ids, b['n_ent'])
        h = torch.cat([ent, self.gate_emb[None].expand(ent.shape[0], G_MAX, -1)], 1) + self.node_in(g['nf'])
        return h * g['node_mask'][..., None]


class GraphWorld(GraphBase):
    def __init__(self, d=128, rounds=3, mode='rgcn'):
        super().__init__(d)
        layer = {'rgcn': RGCNLayer, 'attn': AttnLayer}[mode]
        self.layers = nn.ModuleList([layer(d) for _ in range(rounds)])
        self.rounds = rounds

    def forward(self, b, ids, rounds=None):
        g = build_graph(b)
        h = self.init_state(b, ids, g)
        for lyr in self.layers:
            h = lyr(h, g['rel'], g['node_mask'])
        cand, qrep = self.readout(b, self.emb, h, g, ids)
        return self.heads(cand, qrep)


class RecurrentGraph(GraphBase):
    """H_{t+1} = F(H_t, G): one shared layer iterated R times. Training samples R uniformly in {1..train_max} per batch; evaluation may use any R.
    Full backpropagation through every iteration (nothing is detached)."""

    def __init__(self, d=128, train_max=4, mode='rgcn'):
        super().__init__(d)
        self.layer = {'rgcn': RGCNLayer, 'attn': AttnLayer}[mode](d)
        self.train_max = train_max

    def forward(self, b, ids, rounds=None):
        g = build_graph(b)
        h = self.init_state(b, ids, g)
        if rounds is None:
            rounds = int(torch.randint(1, self.train_max + 1, (1,)).item()) if self.training else self.train_max
        for _ in range(rounds):
            h = self.layer(h, g['rel'], g['node_mask'])
        cand, qrep = self.readout(b, self.emb, h, g, ids)
        return self.heads(cand, qrep)
