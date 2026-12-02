"""Further architectures.

  experts / film : action-conditioned ruler (hard per-action-type expert blocks | type-conditioned FiLM)
  slots          : slot-based latent world (K slots written once from the typed tokens; candidates/queries read ONLY the slots)
  proof          : neural-symbolic proof generator (clause -> pointer to the public fact-query atom it is a function of -> deterministic composition)
  recurrent_cond : recurrent relational reasoner whose iteration is conditioned on the candidate (H_{t+1} = F(H_t, G, Q)); the reuse-test counterpart of
                   the query-free recurrent graph."""
import torch
import torch.nn as nn
import torch.nn.functional as F

from archs import Block
from core import D_ID, Embedder, Heads
from data import ACTION_TYPES, CLAUSE_TYPE, N_CLAUSE, ROLES
from graph import GraphBase, GraphReadout, RGCNLayer, build_graph, G_MAX, M_NODES
from oracle import CLAUSE_IDS

CLAUSE_SIGN = torch.tensor([1 if c.split(':')[1] == 'negative' else 0 for c in CLAUSE_IDS])


class ActionExperts(nn.Module):
    def __init__(self, d=128, heads=4, mode='experts'):
        super().__init__()
        self.mode, self.d = mode, d
        self.emb = Embedder(d)
        self.qblock = Block(d, heads)
        if mode == 'experts':
            self.cblocks = nn.ModuleList([Block(d, heads) for _ in ACTION_TYPES])
        else:
            self.cblock = Block(d, heads)
            self.film = nn.Sequential(nn.Embedding(len(ACTION_TYPES), 64), nn.Linear(64, 4 * d))
        self.norm = nn.LayerNorm(d)
        self.heads = Heads(d)

    def forward(self, b, ids, rounds=None):
        mem = self.emb.tokens(b, ids)
        c = self.emb.candidates(b, ids)
        q = self.qblock(self.emb.queries(b, ids), mem, b['tok_mask'])
        if self.mode == 'experts':
            out = torch.zeros_like(c)
            for t, blk in enumerate(self.cblocks):
                out = torch.where((b['c_type'] == t)[..., None], blk(c, mem, b['tok_mask']), out)
        else:
            g1, b1, g2, b2 = self.film(b['c_type']).chunk(4, -1)
            out = self.cblock(c * (1 + g1) + b1, mem, b['tok_mask'])
            out = out * (1 + g2) + b2
        return self.heads(self.norm(out), self.norm(q))


class SlotWorld(nn.Module):
    """Typed tokens -> K slots by competitive (slot-attention style) cross-attention + GRU, repeated `iters` times. Candidates/queries attend to the slots only."""

    def __init__(self, d=128, slots=16, iters=3, heads=4):
        super().__init__()
        self.K, self.d, self.iters = slots, d, iters
        self.emb = Embedder(d)
        self.slot0 = nn.Parameter(torch.randn(slots, d) * 0.5)
        self.nm, self.ns = nn.LayerNorm(d), nn.LayerNorm(d)
        self.k, self.v, self.q = nn.Linear(d, d), nn.Linear(d, d), nn.Linear(d, d)
        self.gru = nn.GRUCell(d, d)
        self.mlp = nn.Sequential(nn.LayerNorm(d), nn.Linear(d, 2 * d), nn.GELU(), nn.Linear(2 * d, d))
        self.read = Block(d, heads)
        self.norm = nn.LayerNorm(d)
        self.heads = Heads(d)

    def write(self, b, ids):
        mem = self.nm(self.emb.tokens(b, ids))
        B = mem.shape[0]
        k, v = self.k(mem), self.v(mem)
        s = self.slot0[None].expand(B, -1, -1)
        for _ in range(self.iters):
            logit = torch.einsum('bkd,btd->bkt', self.q(self.ns(s)), k) / self.d ** 0.5
            logit = logit.masked_fill(~b['tok_mask'][:, None, :], -1e9)
            att = logit.softmax(1) * b['tok_mask'][:, None, :]                                # competition over slots
            att = att / (att.sum(-1, keepdim=True) + 1e-8)
            upd = torch.einsum('bkt,btd->bkd', att, v)
            s = self.gru(upd.reshape(-1, self.d), s.reshape(-1, self.d)).reshape(B, self.K, self.d)
            s = s + self.mlp(s)
        return s

    def forward(self, b, ids, rounds=None):
        slots = self.write(b, ids)                                                            # the whole world, encoded ONCE
        return self.read_out(b, ids, slots)

    def read_out(self, b, ids, slots):
        c, q = self.emb.candidates(b, ids), self.emb.queries(b, ids)
        both = self.read(torch.cat([c, q], 1), slots, torch.ones(slots.shape[:2], dtype=torch.bool, device=slots.device))
        both = self.norm(both)
        C = c.shape[1]
        return self.heads(both[:, :C], both[:, C:])


class ProofGenerator(nn.Module):
    """Clause -> pointer over the public fact queries -> deterministic status composition.
    A base encoder (ruler | graph) answers every fact query (status of each queried atom). For clause k of a candidate, a LEARNED template (per-clause role
    selectors over the candidate's argument vectors incl. a virtual gate-condition vector, + per-clause predicate preferences) scores which query is the
    atom the clause is a function of; the clause status is the (sign-adjusted) status of the pointed query. NOT_APPLICABLE comes from the base clause head.
    Training: pointer CE (gold supporting query, derived from public clause algebra) + composed-status NLL; evaluation: hard pointer."""

    def __init__(self, base='ruler', d=128, **kw):
        super().__init__()
        from archs import Ruler
        from graph import GraphWorld
        self.base_kind = base
        self.base = Ruler(d=d) if base == 'ruler' else GraphWorld(d=d)
        self.d = d
        self.sel = nn.Parameter(torch.randn(N_CLAUSE, 2, len(ROLES) + 1) * 0.5)               # clause -> position -> role (+ virtual gate-cond role)
        self.pred_pref = nn.Parameter(torch.zeros(N_CLAUSE, 6, 7))
        self.beta = nn.Parameter(torch.tensor(8.0))
        self.world_cross = nn.Linear(d, d, bias=False)
        self.clause_emb = nn.Embedding(N_CLAUSE, d)
        self.register_buffer('sign', CLAUSE_SIGN.clone())
        self.register_buffer('ctype', torch.as_tensor(CLAUSE_TYPE))

    def forward(self, b, ids, rounds=None):
        out = self.base(b, ids)
        B, C, J = b['c_ent'].shape
        U = ids / (ids.shape[-1] ** 0.5)
        ent, role = b['c_ent'], b['c_role']
        uj = torch.gather(U, 1, ent.clamp_min(0).reshape(B, -1)[..., None].expand(-1, -1, U.shape[-1])).reshape(B, C, J, -1) * (ent >= 0)[..., None]
        onehot = F.one_hot(role.clamp_min(0), len(ROLES)).float() * (ent >= 0)[..., None]
        Uc = torch.einsum('bcjr,bcjd->bcrd', onehot, uj)                                       # [B,C,9,D]
        # virtual 10th role: condition entity of the gate on the candidate's (src,dst) edge
        cond = self._gate_cond(b, U, Uc)
        Uc = torch.cat([Uc, cond[:, :, None]], 2)                                              # [B,C,10,D]
        present = torch.cat([onehot.sum(2) > 0, (cond.abs().sum(-1) > 0)[..., None]], -1)       # [B,C,10]
        alpha = self.sel[None, None].masked_fill(~present[:, :, None, None, :], -1e9).softmax(-1)  # [B,C,K,2,10]; absent roles get no mass
        x = torch.einsum('bckpr,bcrd->bckpd', alpha, Uc)                                       # [B,C,K,2,D]
        q = b['q']
        uq = torch.stack([torch.gather(U, 1, q[..., 2 + p].clamp_min(0)[..., None].expand(-1, -1, U.shape[-1])) * (q[..., 2 + p] >= 0)[..., None]
                          for p in range(2)], 2)                                               # [B,Q,2,D]
        match = torch.einsum('bckpd,bqpd->bckq', x, uq)
        pred = self.pred_pref[:, q[..., 0].clamp_min(0), q[..., 1].clamp_min(0)]                # [K,B,Q]
        logit = self.beta * match + pred.permute(1, 0, 2)[:, None]
        logit = logit.masked_fill(~b['q_mask'][:, None, None, :], -1e9)
        out['ptr'] = logit
        pi = logit.softmax(-1) if self.training else F.one_hot(logit.argmax(-1), logit.shape[-1]).float()
        pf = out['fq'].softmax(-1)                                                              # [B,Q,3]
        comp = torch.einsum('bckq,bqs->bcks', pi, pf)
        neg = self.sign[None, None, :, None].bool()
        comp = torch.where(neg, torch.stack([comp[..., 1], comp[..., 0], comp[..., 2]], -1), comp)
        base_p = out['clause'].softmax(-1)
        p_na = base_p[..., 3:4]
        prob = torch.cat([comp * (1 - p_na), p_na], -1) if self.training else torch.cat([comp, torch.zeros_like(p_na)], -1)
        if not self.training:                                                                    # NA decided by the base head's argmax
            na = (out['clause'].argmax(-1) == 3)[..., None]
            prob = torch.where(na, F.one_hot(torch.full_like(out['clause'][..., 0], 3).long(), 4).float(), prob)
        out['clause_base'] = out['clause']
        out['clause'] = torch.log(prob.clamp_min(1e-9))
        return out

    def _gate_cond(self, b, U, Uc):
        B, C = Uc.shape[:2]
        ptr = b['tok_ptr']
        is_g = b['tok_mask'] & (b['tok_kind'] == 2)
        order = (is_g.long().cumsum(1) - 1).clamp(0, G_MAX - 1)
        gu = torch.zeros(B, G_MAX, 3, U.shape[-1], device=U.device)
        bi = torch.arange(B, device=U.device)[:, None].expand_as(is_g)
        for j in range(3):
            v = torch.gather(U, 1, ptr[..., j].clamp_min(0)[..., None].expand(-1, -1, U.shape[-1]))
            gu[bi[is_g], order[is_g], j] = v[is_g]
        src, dst = Uc[:, :, ROLES.index('src')], Uc[:, :, ROLES.index('dst')]
        m = torch.einsum('bcd,bgd->bcg', src, gu[:, :, 0]) * torch.einsum('bcd,bgd->bcg', dst, gu[:, :, 1])
        return torch.einsum('bcg,bgd->bcd', m, gu[:, :, 2])


class RecurrentCond(GraphBase):
    """H_{t+1} = F(H_t, G, Q): the iterated state is conditioned on the candidate Q (its argument entities are marked with their role), so the world is
    re-processed once per candidate. Queries use a candidate-free pass. Same shared layer / random depth as RecurrentGraph."""

    CHUNK = 384

    def __init__(self, d=128, train_max=4):
        super().__init__(d)
        self.layer = RGCNLayer(d)
        self.train_max = train_max
        self.mark = nn.Embedding(len(ROLES) + 1, d)
        self.ctype_in = nn.Embedding(len(ACTION_TYPES), d)

    def _cand_chunk(self, ent, role, ctype, ridx, h0, rel_all, nmask_all, pol_all, ids, rounds):
        """candidate-conditioned iteration for a chunk of (root, candidate) graphs -> [n, d] candidate representations."""
        n, J = ent.shape
        mk = torch.zeros(n, M_NODES, h0.shape[-1], device=h0.device)
        bi = torch.arange(n, device=h0.device)[:, None].expand(n, J)
        valid = ent >= 0
        mk[bi[valid], ent[valid]] = self.mark(role[valid])
        h = h0[ridx] + mk + self.ctype_in(ctype)[:, None]
        rel, nmask = rel_all[ridx], nmask_all[ridx]
        for _ in range(int(rounds)):
            h = self.layer(h, rel, nmask)
        bc = {'c_ent': ent[:, None], 'c_role': role[:, None], 'c_type': ctype[:, None], 'c_mask': torch.ones(n, 1, dtype=torch.bool, device=h0.device),
              'q': torch.zeros(n, 0, 5, dtype=torch.long, device=h0.device), 'q_mask': torch.zeros(n, 0, dtype=torch.bool, device=h0.device)}
        cand, _ = self.readout(bc, self.emb, h, {'rel': rel, 'pol': pol_all[ridx]}, ids[ridx])
        return cand[:, 0]

    def forward(self, b, ids, rounds=None):
        g = build_graph(b)
        h0 = self.init_state(b, ids, g)
        if rounds is None:
            rounds = int(torch.randint(1, self.train_max + 1, (1,)).item()) if self.training else self.train_max
        hq = h0
        for _ in range(rounds):
            hq = self.layer(hq, g['rel'], g['node_mask'])
        # one graph per (root, candidate); processed in chunks (activation-checkpointed in training) so memory is bounded by CHUNK graphs, not by B x C
        B, C, J = b['c_ent'].shape
        flat = b['c_mask'].reshape(-1)
        ridx = torch.arange(B, device=h0.device)[:, None].expand(B, C).reshape(-1)[flat]
        cidx = torch.arange(C, device=h0.device)[None].expand(B, C).reshape(-1)[flat]
        parts = []
        for s0 in range(0, ridx.shape[0], self.CHUNK):
            r_, c_ = ridx[s0:s0 + self.CHUNK], cidx[s0:s0 + self.CHUNK]
            if self.training and torch.is_grad_enabled():
                parts.append(torch.utils.checkpoint.checkpoint(self._cand_chunk, b['c_ent'][r_, c_], b['c_role'][r_, c_], b['c_type'][r_, c_], r_, h0, g['rel'],
                                                               g['node_mask'], g['pol'], ids, torch.tensor(rounds), use_reentrant=False))
            else:
                parts.append(self._cand_chunk(b['c_ent'][r_, c_], b['c_role'][r_, c_], b['c_type'][r_, c_], r_, h0, g['rel'], g['node_mask'], g['pol'], ids, torch.tensor(rounds)))
        cand_flat = torch.cat(parts, 0) if parts else h0.new_zeros(0, h0.shape[-1])
        cand = torch.zeros(B, C, cand_flat.shape[-1], device=h0.device)
        cand[ridx, cidx] = cand_flat
        _, qrep = self.readout({**b, 'c_ent': b['c_ent'][:, :0], 'c_role': b['c_role'][:, :0], 'c_type': b['c_type'][:, :0], 'c_mask': b['c_mask'][:, :0]},
                               self.emb, hq, g, ids)
        return self.heads(cand, qrep)


def _clause_positions():
    pos = torch.full((len(ACTION_TYPES), 4), -1, dtype=torch.long)
    for t, name in enumerate(ACTION_TYPES):
        ks = [k for k, c in enumerate(CLAUSE_IDS) if c.startswith(name + ':')]
        assert len(ks) <= 4
        for j, k in enumerate(ks):
            pos[t, j] = k
    return pos


class EnergyJoint(nn.Module):
    """Structured energy model over a candidate's whole clause-status vector.  Unary potentials come from a ruler encoder; learned pairwise potentials
    (per action type, per clause-position pair, 4x4 status table) couple the <=4 clause variables. Gold never enters the energy: training maximises the exact
    joint likelihood (log-partition by enumeration of all 4^4 assignments), inference returns the exact MAP clause vector (marginals are available)."""

    def __init__(self, d=128, heads=4):
        super().__init__()
        from archs import Ruler
        self.base = Ruler(d=d, heads=heads)
        self.pair = nn.Parameter(torch.zeros(len(ACTION_TYPES), 4, 4, 4, 4))
        self.register_buffer('pos', _clause_positions())
        grid = torch.stack(torch.meshgrid(*[torch.arange(4)] * 4, indexing='ij'), -1).reshape(256, 4)
        self.register_buffer('grid', grid)

    def forward(self, b, ids, rounds=None):
        out = self.base(b, ids)
        u = out['clause']                                                                         # [B,C,27,4]
        pos = self.pos[b['c_type']]                                                               # [B,C,4]
        valid = pos >= 0
        un = torch.gather(u, 2, pos.clamp_min(0)[..., None].expand(-1, -1, -1, 4))                # [B,C,4(pos),4(state)]
        un = un * valid[..., None]
        sc = 0
        for j in range(4):
            sc = sc + un[:, :, j, :][..., self.grid[:, j]]                                         # [B,C,256]
        pt = self.pair[b['c_type']]                                                               # [B,C,4,4,4,4]
        for j in range(4):
            for k in range(j + 1, 4):
                flat = pt[:, :, j, k].reshape(*pt.shape[:2], 16)
                both = (valid[:, :, j] & valid[:, :, k])[..., None]                                   # pair terms exist only between real clause positions
                sc = sc + torch.gather(flat, 2, (self.grid[:, j] * 4 + self.grid[:, k])[None, None].expand(*pt.shape[:2], -1)) * both
        # absent clause positions are pinned to state 0
        bad = (~valid)[..., None, :] & (self.grid[None, None] != 0)                                # [B,C,256,4]
        sc = sc.masked_fill(bad.any(-1), -1e9)
        out['joint_scores'] = sc
        mapi = sc.argmax(-1)                                                                       # exact MAP assignment
        st = self.grid[mapi]                                                                       # [B,C,4]
        hard = torch.full_like(u, -20.0)
        onehot = torch.nn.functional.one_hot(st, 4).float() * 40.0 - 20.0                          # [B,C,4(pos),4(state)]
        for j in range(4):                                                                         # sequential: an absent position never overwrites a real clause
            idx = pos[:, :, j].clamp_min(0)[..., None, None].expand(-1, -1, 1, 4)
            cur = hard.gather(2, idx)
            hard = hard.scatter(2, idx, torch.where(valid[:, :, j, None, None], onehot[:, :, j][:, :, None], cur))
        out['clause_marginal_base'] = u
        out['clause'] = hard
        return out
