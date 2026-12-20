"""Shared model parts: per-batch random orthonormal entity-id vectors (variable binding), typed token / candidate / query embedders, output heads, loss.

Every architecture maps (batch, ids) -> {'clause': [B,C,27,4], 'perm': [B,C,2], 'fq': [B,Q,3]} through the same heads so that comparisons differ
only in how the world is turned into a computational state."""
import torch
import torch.nn as nn
import torch.nn.functional as F

from data import (ACTION_TYPES, CLAUSE_TYPE, MAX_ENT, N_AUX, N_CLAUSE, N_LABELS, ROLES, KINDS, PREDS)

D_ID = 64
CLAUSE_TYPE_T = torch.as_tensor(CLAUSE_TYPE)


def make_ids(batch, generator=None, device=None):
    """Random orthonormal id vectors per root: [B, MAX_ENT, D_ID], rows scaled so coordinates are ~unit variance. Entity names/indices carry no meaning."""
    B = batch['n_ent'].shape[0]
    device = device or batch['n_ent'].device
    g = torch.randn(B, D_ID, D_ID, generator=generator, device='cpu').to(device)
    q, _ = torch.linalg.qr(g)
    return q[:, :MAX_ENT, :] * (D_ID ** 0.5)


def gather_ent(proj, ptr):
    """proj [B,E,K,d] (per-entity, per-slot projection), ptr [B,N,K] (-1 none) -> sum over K of proj[b, ptr[b,n,k], k]  : [B,N,d]."""
    B, N, K = ptr.shape
    out = 0
    for k in range(K):
        idx = ptr[..., k].clamp_min(0)
        v = torch.gather(proj[:, :, k, :], 1, idx[..., None].expand(-1, -1, proj.shape[-1]))
        out = out + v * (ptr[..., k] >= 0)[..., None]
    return out


class Embedder(nn.Module):
    """Embeds typed tokens, candidates and queries into d-dim vectors. Pointers are projected from the per-root id vectors; position j of a token and
    the role of a candidate argument have separate projections."""

    def __init__(self, d):
        super().__init__()
        self.d = d
        self.kind = nn.Embedding(len(KINDS), d)
        self.label = nn.Embedding(N_LABELS, d)
        self.aux = nn.Embedding(N_AUX, d)
        self.num = nn.Linear(2, d)
        self.tok_ptr = nn.Parameter(torch.randn(3, D_ID, d) * D_ID ** -0.5)
        self.role_ptr = nn.Parameter(torch.randn(len(ROLES), D_ID, d) * D_ID ** -0.5)
        self.ctype = nn.Embedding(len(ACTION_TYPES), d)
        self.qpred = nn.Embedding(len(PREDS), d)
        self.qaux = nn.Embedding(N_AUX, d)
        self.qptr = nn.Parameter(torch.randn(3, D_ID, d) * D_ID ** -0.5)
        self.ent_in = nn.Linear(D_ID, d)

    def tokens(self, b, ids):
        proj = torch.einsum('bek,jkd->bejd', ids, self.tok_ptr)
        x = self.kind(b['tok_kind']) + self.label(b['tok_label']) + self.aux(b['tok_aux']) + self.num(b['tok_num']) + gather_ent(proj, b['tok_ptr'])
        return x * b['tok_mask'][..., None]

    def candidates(self, b, ids):
        proj = torch.einsum('bek,rkd->berd', ids, self.role_ptr)                    # [B,E,9,d]
        role, ent = b['c_role'], b['c_ent']
        B, C, J = role.shape
        flat_idx = ent.clamp_min(0) * len(ROLES) + role.clamp_min(0)                  # index into (E*9)
        flat = proj.reshape(B, -1, self.d)
        v = torch.gather(flat, 1, flat_idx.reshape(B, C * J)[..., None].expand(-1, -1, self.d)).reshape(B, C, J, self.d)
        v = (v * (ent >= 0)[..., None]).sum(2)
        return (self.ctype(b['c_type']) + v) * b['c_mask'][..., None]

    def queries(self, b, ids):
        proj = torch.einsum('bek,jkd->bejd', ids, self.qptr)
        q = b['q']
        x = self.qpred(q[..., 0].clamp_min(0)) + self.qaux(q[..., 1].clamp_min(0)) + gather_ent(proj, q[..., 2:5])
        return x * b['q_mask'][..., None]

    def entities(self, ids, n_ent):
        mask = torch.arange(MAX_ENT, device=ids.device)[None] < n_ent[:, None]
        return self.ent_in(ids) * mask[..., None], mask


class Heads(nn.Module):
    def __init__(self, d):
        super().__init__()
        self.clause = nn.Linear(d, N_CLAUSE * 4)
        self.perm = nn.Linear(d, 2)
        self.fq = nn.Linear(d, 3)

    def forward(self, cand_rep, q_rep):
        B, C, _ = cand_rep.shape
        return {'clause': self.clause(cand_rep).reshape(B, C, N_CLAUSE, 4), 'perm': self.perm(cand_rep), 'fq': self.fq(q_rep)}


def loss_fn(out, b, w_fq=0.5, w_perm=0.25, class_weight=None):
    """Per-root mean cross-entropy (never weighted by candidate multiplicity), then mean over roots."""
    yc, yp, yq = b['y_clause'], b['y_perm'], b['y_q']
    B = yc.shape[0]
    lc = F.cross_entropy(out['clause'].reshape(-1, 4), yc.clamp_min(0).reshape(-1), reduction='none', weight=class_weight).reshape(yc.shape)
    mc = (yc >= 0).float()
    l_clause = ((lc * mc).flatten(1).sum(1) / mc.flatten(1).sum(1).clamp_min(1))
    if 'joint_scores' in out:                                                 # structured energy: exact joint NLL of the gold clause vector per candidate
        from archs2 import _clause_positions
        pos = _clause_positions().to(yc.device)[b['c_type']]                  # [B,C,4]
        gy = torch.gather(yc, 2, pos.clamp_min(0)).clamp_min(0) * (pos >= 0)
        gi = (gy[..., 0] * 64 + gy[..., 1] * 16 + gy[..., 2] * 4 + gy[..., 3])
        sc = out['joint_scores']
        nll = torch.logsumexp(sc, -1) - torch.gather(sc, 2, gi[..., None])[..., 0]
        cm = b['c_mask'].float()
        l_clause = (nll * cm).sum(1) / cm.sum(1).clamp_min(1)
    lq = F.cross_entropy(out['fq'].reshape(-1, 3), yq.clamp_min(0).reshape(-1), reduction='none').reshape(yq.shape)
    mq = (yq >= 0).float()
    l_fq = (lq * mq).sum(1) / mq.sum(1).clamp_min(1)
    lp = F.cross_entropy(out['perm'].reshape(-1, 2), yp.clamp_min(0).reshape(-1), reduction='none').reshape(yp.shape)
    mp = (yp >= 0).float()
    l_perm = (lp * mp).sum(1) / mp.sum(1).clamp_min(1)
    per_root = l_clause + w_fq * l_fq + w_perm * l_perm
    parts = {'clause': l_clause.mean().item(), 'fq': l_fq.mean().item(), 'perm': l_perm.mean().item()}
    if 'ptr' in out:                                                          # proof generator: pointer CE on the gold supporting query + base clause head
        yp = b['y_ptr']
        lp_ = F.cross_entropy(out['ptr'].reshape(-1, out['ptr'].shape[-1]), yp.clamp_min(0).reshape(-1), reduction='none').reshape(yp.shape)
        mp_ = (yp >= 0).float()
        l_ptr = (lp_ * mp_).flatten(1).sum(1) / mp_.flatten(1).sum(1).clamp_min(1)
        lb = F.cross_entropy(out['clause_base'].reshape(-1, 4), yc.clamp_min(0).reshape(-1), reduction='none').reshape(yc.shape)
        l_base = (lb * mc).flatten(1).sum(1) / mc.flatten(1).sum(1).clamp_min(1)
        per_root = per_root + 0.5 * l_ptr + 0.5 * l_base
        parts['ptr'], parts['base'] = l_ptr.mean().item(), l_base.mean().item()
    return per_root.mean(), parts


def count_params(model):
    return sum(p.numel() for p in model.parameters())
