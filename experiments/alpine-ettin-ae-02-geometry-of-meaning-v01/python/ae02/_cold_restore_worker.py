import json, subprocess, sys, torch
from pathlib import Path
from ae02.encoding import AE02Vocabulary, collate_ae02_batch
from ae02.hosts_and_continuity import NonlinearHostOrgan, _eval_skill_from_state

cli, cap_bin, ckpt_p, st_p, ep_c_p, regime = sys.argv[1:7]
# First verify capsule via compiled Rust CLI in cold process!
subprocess.check_call([cli, "verify-capsule", "--capsule", cap_bin, "--parent-gen", "ae02_train_v1", "--schema-id", "alpine_ettin.ae02.capsule/1"], stdout=subprocess.DEVNULL)

dev = "cuda" if torch.cuda.is_available() else "cpu"
vocab = AE02Vocabulary()
m = NonlinearHostOrgan("H3_SEAM", edge_dim=24, regime="GUARDED").to(dev)
m.load_state_dict(torch.load(ckpt_p, map_location=dev))
m.eval()

loaded = torch.load(st_p, map_location=dev)
ep_C = json.loads(Path(ep_c_p).read_text(encoding="utf-8"))
bC = collate_ae02_batch([ep_C], vocab=vocab, lexical_mode="episode_local", include_targets=False, device=dev)

e_f, e_s, d_c = loaded["e_fast"], loaded["e_slow"], loaded["d_clock"]
if regime == "CR0":  # Cold zero state
    init_st = m.init_three_clock_state(1, dev)
elif regime == "CR1":  # Restores e, zeroes d!
    init_st = (e_f, e_s, torch.zeros_like(d_c))
elif regime == "CR2":  # Corrupts/swaps e!
    init_st = (torch.roll(e_f, shifts=1, dims=1), torch.roll(e_s, shifts=1, dims=1), d_c)
elif regime == "CR3":  # Full Three-Clock restore!
    init_st = (e_f, e_s, d_c)
else:
    raise ValueError(regime)

with torch.no_grad():
    post_C = m.step_experience(bC, init_state=init_st, trust_gated_plasticity=True)
    final_st = (post_C["e_fast"], post_C["e_slow"], post_C["d_clock"])

verbs_6 = ["av0_glim", "av1_vorn", "bv0_plix", "bv1_zelt", "cv0_kraf", "cv1_morn"]
evals = {
    "A_swap01": _eval_skill_from_state(m, final_st, vocab, verbs_6, [("av0_glim", [0, 1])], [4, 2, 6, 1], [2, 4, 6, 1], dev),
    "B_move10": _eval_skill_from_state(m, final_st, vocab, verbs_6, [("bv0_plix", [0, 1])], [4, 2, 6, 1], [2, 0, 6, 1], dev),
    "C_copy10": _eval_skill_from_state(m, final_st, vocab, verbs_6, [("cv0_kraf", [0, 1])], [4, 2, 6, 1], [2, 2, 6, 1], dev),
    "AoB_swap_then_move": _eval_skill_from_state(m, final_st, vocab, verbs_6, [("av0_glim", [0, 1]), ("bv0_plix", [0, 1])], [4, 2, 6, 1], [4, 0, 6, 1], dev),
    "BoC_move_then_copy": _eval_skill_from_state(m, final_st, vocab, verbs_6, [("bv0_plix", [0, 1]), ("cv0_kraf", [0, 1])], [4, 2, 6, 1], [0, 0, 6, 1], dev),
}
print(json.dumps({"regime": regime, "evals": evals, "score": sum(int(v) for v in evals.values()) / len(evals)}))
