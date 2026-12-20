"""Stage 2 baselines for CLAUDIA-GF: OracleRef, TypedMLP, and RulerBaseline.

All baselines follow the unified public-input ABI in curriculum.gf_abi:
  model(batch, ids, rounds=None) -> {'clause': [B,C,N_CLAUSE,4], 'perm': [B,C,2], 'fq': [B,Q,3], 'q_conflict': [B,Q,2], 'c_conflict': [B,C,2]}

Run end-to-end Stage 2 baseline evaluation & training:
  python -B C:\\code land\\clean-rust\\experiments\\claudia-gf-v01\\src\\models\\baselines.py
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import sys
import time
from pathlib import Path

sys.dont_write_bytecode = True

SRC_DIR = Path(__file__).resolve().parents[1]
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

import torch  # noqa: E402
import torch.nn as nn  # noqa: E402

from curriculum import gf_abi as abi  # noqa: E402
from curriculum import gf_curriculum as curr  # noqa: E402
from curriculum.gf_oracle import evaluate_batch_tensors  # noqa: E402
import train_utils as tu  # noqa: E402

RUNS_DIR = Path(r"D:\codex-runs\claudia-gf-v01\runs\baselines")


class OracleRef(nn.Module):
    """Deterministic symbolic oracle baseline reading ONLY public tensor fields."""

    def __init__(self, **kwargs):
        super().__init__()
        self.register_buffer("_dummy", torch.zeros(1), persistent=False)

    def forward(self, b: dict, ids=None, rounds=None) -> dict:
        return evaluate_batch_tensors(b)


class TypedMLP(nn.Module):
    """Shallow typed global-pooling control (permutation & entity-relabelling equivariant)."""

    def __init__(self, d: int = 128, ffn_mult: int = 2):
        super().__init__()
        self.d = d
        self.emb = abi.GFEmbedder(d)
        self.world_mlp = nn.Sequential(
            nn.Linear(2 * d, d * ffn_mult),
            nn.GELU(),
            nn.Linear(d * ffn_mult, d),
            nn.LayerNorm(d),
        )
        self.cand_mlp = nn.Sequential(
            nn.Linear(2 * d, d * ffn_mult),
            nn.GELU(),
            nn.Linear(d * ffn_mult, d),
            nn.LayerNorm(d),
        )
        self.q_mlp = nn.Sequential(
            nn.Linear(2 * d, d * ffn_mult),
            nn.GELU(),
            nn.Linear(d * ffn_mult, d),
            nn.LayerNorm(d),
        )
        self.heads = abi.GFHeads(d)

    def forward(self, b: dict, ids: torch.Tensor, rounds=None) -> dict:
        mem = self.emb.tokens(b, ids)  # [B, T, d]
        mask = b["tok_mask"]
        denom = mask.sum(1, keepdim=True).clamp_min(1).to(mem.dtype)
        mean_pool = mem.sum(1) / denom
        masked_for_max = mem.masked_fill(~mask[..., None], -1e9)
        has_tok = mask.sum(1, keepdim=True) > 0
        max_pool = torch.where(has_tok, masked_for_max.max(1).values, torch.zeros_like(mean_pool))
        w = self.world_mlp(torch.cat([mean_pool, max_pool], dim=-1))

        c = self.emb.candidates(b, ids)
        q = self.emb.queries(b, ids)
        w_c = w[:, None, :].expand(-1, c.shape[1], -1)
        w_q = w[:, None, :].expand(-1, q.shape[1], -1)
        c_rep = c + self.cand_mlp(torch.cat([c, w_c], dim=-1))
        q_rep = q + self.q_mlp(torch.cat([q, w_q], dim=-1))
        return self.heads(c_rep, q_rep)


class RulerBlock(nn.Module):
    """Pre-norm cross-attention (queries -> world memory) + GELU FFN, reconstructed from Claudia archs.py."""

    def __init__(self, d: int, heads: int, ffn_mult: int = 2):
        super().__init__()
        self.nq = nn.LayerNorm(d)
        self.nm = nn.LayerNorm(d)
        self.attn = nn.MultiheadAttention(d, heads, batch_first=True)
        self.nf = nn.LayerNorm(d)
        self.ffn = nn.Sequential(
            nn.Linear(d, d * ffn_mult),
            nn.GELU(),
            nn.Linear(d * ffn_mult, d),
        )

    def forward(self, q: torch.Tensor, mem: torch.Tensor, mem_mask: torch.Tensor) -> torch.Tensor:
        a, _ = self.attn(self.nq(q), self.nm(mem), self.nm(mem), key_padding_mask=~mem_mask, need_weights=False)
        q = q + a
        return q + self.ffn(self.nf(q))


class RulerBaseline(nn.Module):
    """Typed cross-attention control reconstructed from historical Claudia/source/archs.py."""

    def __init__(self, d: int = 128, heads: int = 4, layers: int = 1, enc_layers: int = 0):
        super().__init__()
        self.d = d
        self.emb = abi.GFEmbedder(d)
        self.enc = (
            nn.TransformerEncoder(
                nn.TransformerEncoderLayer(d, heads, 2 * d, dropout=0.0, batch_first=True, norm_first=True),
                enc_layers,
                enable_nested_tensor=False,
            )
            if enc_layers > 0
            else None
        )
        self.blocks = nn.ModuleList([RulerBlock(d, heads) for _ in range(layers)])
        self.out_norm = nn.LayerNorm(d)
        self.heads = abi.GFHeads(d)

    def forward(self, b: dict, ids: torch.Tensor, rounds=None) -> dict:
        mem = self.emb.tokens(b, ids)
        if self.enc is not None:
            mem = self.enc(mem, src_key_padding_mask=~b["tok_mask"])
        c = self.emb.candidates(b, ids)
        q = self.emb.queries(b, ids)
        both = torch.cat([c, q], dim=1)
        for blk in self.blocks:
            both = blk(both, mem, b["tok_mask"])
        both = self.out_norm(both)
        C = c.shape[1]
        return self.heads(both[:, :C], both[:, C:])


BASELINES = {
    "oracle_ref": lambda **kw: OracleRef(**kw),
    "typed_mlp": lambda **kw: TypedMLP(**kw),
    "ruler_baseline": lambda **kw: RulerBaseline(**kw),
}


def build_baseline(name: str, **cfg) -> nn.Module:
    if name not in BASELINES:
        raise KeyError(f"Unknown baseline: {name}")
    return BASELINES[name](**cfg)


def _eval_all_splits(model: nn.Module, splits: dict, device: str, batch_size: int) -> dict:
    out = {}
    for sp, items in splits.items():
        t0 = time.time()
        sc = tu.evaluate_disaggregated(model, items, device=device, batch_size=batch_size)
        sc["eval_seconds"] = round(time.time() - t0, 3)
        out[sp] = sc
    return out


def _compact_headline(evals: dict) -> dict:
    h = {}
    for sp, sc in evals.items():
        ov = sc["overall"]
        entry = {
            "fq_acc": ov["fq_acc"],
            "clause_acc": ov["clause_acc"],
            "cand_exact": ov["cand_exact"],
            "legality_acc": ov["legality_acc"],
            "perm_acc": ov["perm_acc"],
            "root_exact_all": ov["root_exact_all"],
            "fq_unk_f1": ov["fq_unknown"]["f1"],
            "clause_unk_f1": ov["clause_unknown"]["f1"],
            "q_conflict_acc": ov["q_conflict_acc"],
            "q_conflict_f1": ov["q_conflict_f1"]["f1"],
        }
        if "b1_completeness" in sc:
            entry["b1_fq_cells"] = {k: v["acc"] for k, v in sc["b1_completeness"]["fq_by_cell"].items()}
        if "b2_role_binding" in sc:
            entry["b2_fq_swaps"] = {k: v["acc"] for k, v in sc["b2_role_binding"]["fq_by_swap_type"].items()}
            entry["b2_cand_swaps"] = {k: v["acc"] for k, v in sc["b2_role_binding"]["cand_exact_by_swap_type"].items()}
        if "b3_depth" in sc:
            entry["b3_fq_target_depths"] = {k: v["acc"] for k, v in sc["b3_depth"]["fq_target_by_depth"].items()}
            entry["b3_cand_depths"] = {k: v["acc"] for k, v in sc["b3_depth"]["cand_exact_by_depth"].items()}
        if "b4_revision" in sc:
            b4o = sc["b4_revision"]["overall"]
            entry["b4"] = {
                "pair_exact": b4o["pair_exact"],
                "fq_flip_recovered": b4o["fq_flip_recovered"],
                "fq_unaffected_preserved": b4o["fq_unaffected_preserved_correct"],
                "fq_cross_binding_interference": b4o["fq_cross_binding_interference"],
                "clause_flip_recovered": b4o["clause_flip_recovered"],
                "clause_unaffected_preserved": b4o["clause_unaffected_preserved_correct"],
                "perm_flip_recovered": b4o["perm_flip_recovered"],
                "perm_unaffected_preserved": b4o["perm_unaffected_preserved_correct"],
            }
        h[sp] = entry
    return h


def run_stage2_baselines(
    out_dir: Path = RUNS_DIR,
    cache_dir: Path = curr.CACHE_DIR,
    batch_size: int = 32,
    subset_steps: int = 250,
    train_steps: int = 4000,
    seed: int = 0,
    device_req: str = "auto",
) -> dict:
    assert batch_size <= 64, f"Preflight requires batch_size <= 64, got {batch_size}"
    out_dir.mkdir(parents=True, exist_ok=True)
    device, gpu_info = tu.select_device(device_req)
    t_start = dt.datetime.now(dt.timezone.utc).isoformat()
    print(f"[{t_start}] Stage 2 Baselines starting: device={device} batch_size={batch_size} gpu_info={json.dumps(gpu_info)}", flush=True)

    train_items = curr.load_split("TRAIN", cache_dir)
    dev_in = curr.load_split("DEV_IN", cache_dir)
    dev_depth = curr.load_split("DEV_EXTRAP_DEPTH", cache_dir)
    dev_size = curr.load_split("DEV_EXTRAP_SIZE", cache_dir)

    fit_items, val_items = tu.split_train_families(train_items, val_frac=0.1)
    sub_128 = tu.select_subset(fit_items, n_roots=128)
    eval_splits = {
        "TRAIN_val": val_items,
        "DEV_IN": dev_in,
        "DEV_EXTRAP_DEPTH": dev_depth,
        "DEV_EXTRAP_SIZE": dev_size,
    }
    print(f"Splits loaded: fit={len(fit_items)} val={len(val_items)} sub128={len(sub_128)} dev_in={len(dev_in)} dev_depth={len(dev_depth)} dev_size={len(dev_size)}", flush=True)

    summary_report = {
        "schema": "claudia_gf.stage2_baselines.v1",
        "started_utc": t_start,
        "device": device,
        "gpu_telemetry_start": gpu_info,
        "batch_size": batch_size,
        "train_steps": train_steps,
        "subset_steps": subset_steps,
        "seed": seed,
        "runs": {},
    }

    # 1. OracleRef (0 params, public-input deterministic oracle)
    print("\n=== Running OracleRef ===", flush=True)
    orc = OracleRef().to(device)
    orc_inv = tu.verify_invariances(orc, val_items, device=device)
    orc_evals = _eval_all_splits(orc, eval_splits, device=device, batch_size=min(48, batch_size))
    orc_lat_in = tu.benchmark_latency(orc, dev_in, devices=("cpu",), batch_size=batch_size)
    orc_res = {
        "arch": "oracle_ref",
        "params": 0,
        "invariances": orc_inv,
        "latency_dev_in": orc_lat_in,
        "evals": orc_evals,
        "headline": _compact_headline(orc_evals),
    }
    orc_path = out_dir / "oracle_ref_results.json"
    orc_path.write_text(json.dumps(orc_res, indent=2) + "\n", encoding="utf-8")
    summary_report["runs"]["oracle_ref"] = {
        "params": 0,
        "invariances": orc_inv,
        "latency_dev_in": orc_lat_in,
        "headline": orc_res["headline"],
        "results_path": str(orc_path),
        "results_sha256": tu.sha256_file(orc_path),
    }
    for sp, h in orc_res["headline"].items():
        print(f"  [OracleRef] {sp:17s} fq={h['fq_acc']:.4f} clause={h['clause_acc']:.4f} cand={h['cand_exact']:.4f} root_all={h['root_exact_all']:.4f}", flush=True)

    # 2. TypedMLP & RulerBaseline (n=128 small-subset fit + full TRAIN -> DEV)
    model_specs = [
        ("typed_mlp", {"d": 128, "ffn_mult": 2}, 1.5e-3),
        ("ruler_baseline", {"d": 128, "heads": 4, "layers": 1, "enc_layers": 0}, 1e-3),
    ]

    for name, cfg, lr in model_specs:
        print(f"\n=== Running {name} (n=128 subset fit + full TRAIN) ===", flush=True)
        run_sub_dir = out_dir / name
        run_sub_dir.mkdir(parents=True, exist_ok=True)

        # (a) Mandatory n=128 small-subset overfit check
        m_sub = build_baseline(name, **cfg)
        n_params = abi.count_params(m_sub)
        sub_stats = tu.train_model(
            m_sub,
            sub_128,
            sub_128,
            run_sub_dir / "sub128",
            steps=subset_steps,
            batch_size=min(32, batch_size),
            lr=2e-3,
            warmup=30,
            seed=seed,
            eval_every=subset_steps,
            device=device,
            run_label=f"{name}_sub128",
        )
        sub_eval = tu.evaluate_disaggregated(m_sub, sub_128, device=device, batch_size=min(32, batch_size))
        print(
            f"  [{name} n=128] params={n_params} fq={sub_eval['overall']['fq_acc']:.4f} "
            f"clause={sub_eval['overall']['clause_acc']:.4f} cand={sub_eval['overall']['cand_exact']:.4f}",
            flush=True,
        )

        # (b) Full TRAIN -> TRAIN-val prospective run (fresh seed)
        m_full = build_baseline(name, **cfg)
        inv_pre = tu.verify_invariances(m_full.to(device), val_items, device=device)
        train_stats = tu.train_model(
            m_full,
            fit_items,
            val_items,
            run_sub_dir,
            steps=train_steps,
            batch_size=batch_size,
            lr=lr,
            warmup=250,
            seed=seed,
            eval_every=500,
            device=device,
            run_label=name,
        )
        inv_post = tu.verify_invariances(m_full, val_items, device=device)

        # (c) Single frozen DEV evaluation + latency benchmarks
        evals = _eval_all_splits(m_full, eval_splits, device=device, batch_size=min(48, batch_size))
        lat_in = tu.benchmark_latency(m_full, dev_in, devices=("cpu", "cuda"), batch_size=batch_size)
        lat_size = tu.benchmark_latency(m_full, dev_size, devices=("cpu", "cuda"), batch_size=batch_size)

        res_payload = {
            "arch": name,
            "cfg": cfg,
            "params": n_params,
            "lr": lr,
            "invariances_pre": inv_pre,
            "invariances_post": inv_post,
            "sub128_fit": {
                "steps": subset_steps,
                "train_stats": sub_stats,
                "sub128_overall": sub_eval["overall"],
            },
            "full_train_stats": train_stats,
            "latency_dev_in": lat_in,
            "latency_dev_extrap_size": lat_size,
            "evals": evals,
            "headline": _compact_headline(evals),
        }
        res_path = out_dir / f"{name}_results.json"
        res_path.write_text(json.dumps(res_payload, indent=2) + "\n", encoding="utf-8")

        summary_report["runs"][name] = {
            "cfg": cfg,
            "params": n_params,
            "invariances_post": inv_post,
            "sub128_overall": sub_eval["overall"],
            "train_elapsed_s": train_stats["elapsed_s"],
            "train_peak_vram_mb": train_stats["peak_vram_mb"],
            "train_rss_peak_mb": train_stats["rss_peak_mb"],
            "checkpoint_path": train_stats["checkpoint_path"],
            "checkpoint_sha256": train_stats["checkpoint_sha256"],
            "latency_dev_in": lat_in,
            "latency_dev_extrap_size": lat_size,
            "headline": res_payload["headline"],
            "results_path": str(res_path),
            "results_sha256": tu.sha256_file(res_path),
        }
        for sp, h in res_payload["headline"].items():
            print(f"  [{name}] {sp:17s} fq={h['fq_acc']:.4f} clause={h['clause_acc']:.4f} cand={h['cand_exact']:.4f} root_all={h['root_exact_all']:.4f}", flush=True)

    summary_report["completed_utc"] = dt.datetime.now(dt.timezone.utc).isoformat()
    sum_path = out_dir / "stage2_baselines_summary.json"
    sum_path.write_text(json.dumps(summary_report, indent=2) + "\n", encoding="utf-8")
    print(f"\nSaved Stage 2 baselines summary -> {sum_path} (sha256={tu.sha256_file(sum_path)})", flush=True)
    return summary_report


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(RUNS_DIR))
    ap.add_argument("--cache", default=str(curr.CACHE_DIR))
    ap.add_argument("--batch_size", type=int, default=32)
    ap.add_argument("--subset_steps", type=int, default=250)
    ap.add_argument("--train_steps", type=int, default=4000)
    ap.add_argument("--seed", type=int, default=0)
    ap.add_argument("--device", default="auto", choices=["auto", "cuda", "cpu"])
    args = ap.parse_args()
    run_stage2_baselines(
        out_dir=Path(args.out),
        cache_dir=Path(args.cache),
        batch_size=args.batch_size,
        subset_steps=args.subset_steps,
        train_steps=args.train_steps,
        seed=args.seed,
        device_req=args.device,
    )


if __name__ == "__main__":
    main()
