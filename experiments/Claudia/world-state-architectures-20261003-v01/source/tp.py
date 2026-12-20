"""Tensor-product / role-binding world memory.

The world is written into explicit binding tensors over the per-root orthonormal entity-id vectors u_e (unit norm):
  M2_t = sum_{fact (a,b) of channel t} u_a (x) u_b      binary relations (facts, declared-complete edge slots, goal relations)   [B,10,64,64]
  M1_k = sum_{entity e with feature k} u_e               unary features (state facts, declared state/location slots, goal state)  [B,11,64]
  gates: the 3-ary binding (src (x) dst (x) cond-entity) is kept in factored form (<=4 terms) with its condition (attr,value).
Candidates keep their arguments as SEPARATELY ADDRESSABLE ROLE VECTORS Uc[b,c,role] = u_{entity bound to role}. A read head chooses, per action type, a soft
selection over roles for its two unbinding positions (learned; nothing tells it which role pair a clause concerns), and READS the memories by bilinear
unbinding x^T M2_t y, u_x^T M1_k, an identity read x.y, and a two-hop gate read (gate edge -> condition entity -> its state).
The read scalars feed a small MLP -> the shared clause/query heads.  Nothing else sees the world: all world knowledge passes through the binding tensors."""
import torch
import torch.nn as nn

from core import Embedder, Heads
from data import ACTION_TYPES, ROLES, N_AUX
from graph import build_graph, M_NODES, G_MAX

N_BIN, N_UN = 10, 11
N_READ_FEAT = N_BIN * 2 + N_UN * 2 + 1 + 1 + 4 + 1


class TensorProduct(nn.Module):
    def __init__(self, d=128, heads=8, hidden=256, gate_hop=True):
        super().__init__()
        self.H, self.d, self.gate_hop = heads, d, gate_hop
        self.emb = Embedder(d)
        self.sel = nn.Parameter(torch.randn(len(ACTION_TYPES), heads, 2, len(ROLES) + 1) * 0.5)      # per action type, per head, per position: roles (+null)
        feat = heads * N_READ_FEAT
        self.cmlp = nn.Sequential(nn.Linear(feat + d + 2, hidden), nn.GELU(), nn.Linear(hidden, hidden), nn.GELU(), nn.Linear(hidden, d))
        self.qmlp = nn.Sequential(nn.Linear(N_READ_FEAT + 2 * d, hidden), nn.GELU(), nn.Linear(hidden, hidden), nn.GELU(), nn.Linear(hidden, d))
        self.pol = nn.Linear(2, 2)
        self.norm_c, self.norm_q = nn.LayerNorm(d), nn.LayerNorm(d)
        self.heads = Heads(d)

    # ---- world -> binding tensors
    def write(self, b, ids, g):
        U = ids / (ids.shape[-1] ** 0.5)                                                        # unit-norm rows
        rel, nf = g['rel'][:, :40, :40], g['nf'][:, :40]
        M2 = torch.einsum('bie,bijt,bjf->btef', U, rel[..., :N_BIN], U)
        M1 = torch.einsum('bie,bik->bke', U, nf[..., :N_UN])
        ptr = b['tok_ptr']
        is_g = b['tok_mask'] & (b['tok_kind'] == 2)
        order = (is_g.long().cumsum(1) - 1).clamp(0, G_MAX - 1)
        B = ids.shape[0]
        gate_u = torch.zeros(B, G_MAX, 3, U.shape[-1], device=ids.device)
        gate_a = torch.zeros(B, G_MAX, 4, device=ids.device)
        bi = torch.arange(B, device=ids.device)[:, None].expand_as(is_g)
        for j in range(3):
            v = torch.gather(U, 1, ptr[..., j].clamp_min(0)[..., None].expand(-1, -1, U.shape[-1]))
            gate_u[bi[is_g], order[is_g], j] = v[is_g]
        gate_a[bi[is_g], order[is_g], (b['tok_aux'][is_g] - 1).clamp(0, 3)] = 1.0
        return U, M2, M1, gate_u, gate_a

    # ---- bilinear unbinding
    def read(self, x, y, M2, M1, gate_u, gate_a):
        """x,y [B,N,H,D] -> features [B,N,H,N_READ_FEAT]."""
        s2 = torch.einsum('bnhd,btde,bnhe->bnht', x, M2, y)
        s2r = torch.einsum('bnhd,btde,bnhe->bnht', y, M2, x)
        s1x = torch.einsum('bnhd,bkd->bnhk', x, M1)
        s1y = torch.einsum('bnhd,bkd->bnhk', y, M1)
        eq = (x * y).sum(-1, keepdim=True)
        mx = torch.einsum('bnhd,bgd->bnhg', x, gate_u[:, :, 0])
        my = torch.einsum('bnhd,bgd->bnhg', y, gate_u[:, :, 1])
        m = mx * my
        exist = m.sum(-1, keepdim=True)
        if self.gate_hop:
            condvec = torch.einsum('bnhg,bgd->bnhd', m, gate_u[:, :, 2])
            condattr = torch.einsum('bnhg,bga->bnha', m, gate_a)
            st = torch.einsum('bnhd,bad->bnha', condvec, M1[:, :4])
            hop = condattr * st
        else:
            hop = torch.zeros(*x.shape[:3], 4, device=x.device)
        sat = hop.sum(-1, keepdim=True)
        return torch.cat([s2, s2r, s1x, s1y, eq, exist, hop, sat], -1)

    def forward(self, b, ids, rounds=None):
        g = build_graph(b)
        U, M2, M1, gate_u, gate_a = self.write(b, ids, g)
        B, C, J = b['c_ent'].shape
        ent, role = b['c_ent'], b['c_role']
        uj = torch.gather(U, 1, ent.clamp_min(0).reshape(B, -1)[..., None].expand(-1, -1, U.shape[-1])).reshape(B, C, J, -1) * (ent >= 0)[..., None]
        onehot = torch.nn.functional.one_hot(role.clamp_min(0), len(ROLES)).float() * (ent >= 0)[..., None]       # [B,C,J,R]
        Uc = torch.einsum('bcjr,bcjd->bcrd', onehot, uj)                                           # separately addressable role vectors
        present = onehot.sum(2) > 0                                                                  # [B,C,R]
        logit = self.sel[b['c_type']]                                                                 # [B,C,H,2,R+1]
        pres = torch.cat([present, torch.ones_like(present[..., :1])], -1)[:, :, None, None, :]
        logit = logit.masked_fill(~pres, -1e9)
        alpha = logit.softmax(-1)[..., :len(ROLES)]                                                   # null slot contributes the zero vector
        x = torch.einsum('bchr,bcrd->bchd', alpha[:, :, :, 0], Uc)
        y = torch.einsum('bchr,bcrd->bchd', alpha[:, :, :, 1], Uc)
        feats = self.read(x, y, M2, M1, gate_u, gate_a).flatten(2)                                   # [B,C,H*F]
        pol = self.pol(torch.gather(g['pol'], 1, b['c_type'][..., None].expand(-1, -1, 2)))
        cand = self.norm_c(self.cmlp(torch.cat([feats, self.emb.ctype(b['c_type']), pol], -1)) * b['c_mask'][..., None])
        q = b['q']
        qx = torch.gather(U, 1, q[..., 2].clamp_min(0)[..., None].expand(-1, -1, U.shape[-1])) * (q[..., 2] >= 0)[..., None]
        qy = torch.gather(U, 1, q[..., 3].clamp_min(0)[..., None].expand(-1, -1, U.shape[-1])) * (q[..., 3] >= 0)[..., None]
        qf = self.read(qx[:, :, None], qy[:, :, None], M2, M1, gate_u, gate_a)[:, :, 0]
        qrep = self.norm_q(self.qmlp(torch.cat([qf, self.emb.qpred(q[..., 0].clamp_min(0)), self.emb.qaux(q[..., 1].clamp_min(0))], -1)) * b['q_mask'][..., None])
        return self.heads(cand, qrep)

    def role_selection(self):
        """Learned role selectors (action type -> head -> position -> role distribution); a diagnostic for what the binder discovered."""
        return torch.softmax(self.sel, -1).detach().cpu()
