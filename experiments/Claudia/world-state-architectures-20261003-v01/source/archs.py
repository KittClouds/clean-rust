"""Architectures. All share Embedder/Heads/loss from core and the input ABI of data.py.

  ruler  : ordinary typed cross-attention reference (candidate/query tokens attend to typed world tokens; 1 cross-attention layer, 1 FFN)
Later versions are registered in ARCHS as they are added (see LEDGER.md)."""
import torch
import torch.nn as nn

from core import Embedder, Heads, make_ids


class Block(nn.Module):
    """cross-attention (queries -> memory) + FFN, pre-norm, residual."""

    def __init__(self, d, heads, ffn_mult=2):
        super().__init__()
        self.nq, self.nm = nn.LayerNorm(d), nn.LayerNorm(d)
        self.attn = nn.MultiheadAttention(d, heads, batch_first=True)
        self.nf = nn.LayerNorm(d)
        self.ffn = nn.Sequential(nn.Linear(d, d * ffn_mult), nn.GELU(), nn.Linear(d * ffn_mult, d))

    def forward(self, q, mem, mem_mask):
        a, _ = self.attn(self.nq(q), self.nm(mem), self.nm(mem), key_padding_mask=~mem_mask, need_weights=False)
        q = q + a
        return q + self.ffn(self.nf(q))


class Ruler(nn.Module):
    def __init__(self, d=128, heads=4, layers=1, enc_layers=0):
        super().__init__()
        self.emb = Embedder(d)
        # optional ordinary transformer encoder over the world tokens (capacity control; the reference ruler has enc_layers=0)
        self.enc = nn.TransformerEncoder(nn.TransformerEncoderLayer(d, heads, 2 * d, dropout=0.0, batch_first=True, norm_first=True), enc_layers,
                                         enable_nested_tensor=False) if enc_layers else None
        self.blocks = nn.ModuleList([Block(d, heads) for _ in range(layers)])
        self.heads = Heads(d)
        self.out_norm = nn.LayerNorm(d)

    def forward(self, b, ids, rounds=None):
        mem = self.emb.tokens(b, ids)
        if self.enc is not None:
            mem = self.enc(mem, src_key_padding_mask=~b['tok_mask'])
        c = self.emb.candidates(b, ids)
        q = self.emb.queries(b, ids)
        # candidates and queries are scored independently against the (shared) world memory
        both = torch.cat([c, q], 1)
        for blk in self.blocks:
            both = blk(both, mem, b['tok_mask'])
        both = self.out_norm(both)
        C = c.shape[1]
        return self.heads(both[:, :C], both[:, C:])


from graph import GraphWorld, RecurrentGraph
from tp import TensorProduct

ARCHS = {'ruler': lambda **kw: Ruler(**kw), 'ruler_deep': lambda **kw: Ruler(enc_layers=3, layers=3, **kw), 'graph': lambda **kw: GraphWorld(**kw), 'recurrent': lambda **kw: RecurrentGraph(**kw),
         'tp': lambda **kw: TensorProduct(**kw)}


def _register():
    from archs2 import ActionExperts, SlotWorld, ProofGenerator, RecurrentCond, EnergyJoint
    ARCHS.update({'experts': lambda **kw: ActionExperts(mode='experts', **kw), 'film': lambda **kw: ActionExperts(mode='film', **kw),
                  'slots': lambda **kw: SlotWorld(**kw), 'proof': lambda **kw: ProofGenerator(**kw), 'recurrent_cond': lambda **kw: RecurrentCond(**kw), 'energy': lambda **kw: EnergyJoint(**kw)})


_register()
