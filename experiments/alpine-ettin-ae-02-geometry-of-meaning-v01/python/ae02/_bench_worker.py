import json, sys, time, torch
from ae02.common import load_jsonl, AE02_OPEN_POP_DIR, AE02_CKPT_DIR
from ae02.encoding import AE02Vocabulary, collate_ae02_batch
from ae02.organs import SemanticMemoryOrgan
from ae02.equivariant_organ import EquivariantEdgeOrgan
from ae02.hosts_and_continuity import NonlinearHostOrgan

spec = sys.argv[1]
reps = int(sys.argv[2])
warmups = int(sys.argv[3])

vocab = AE02Vocabulary()
eps = load_jsonl(AE02_OPEN_POP_DIR / "ae02_select.jsonl")[:64]
dev = "cuda" if torch.cuda.is_available() else "cpu"

if spec == "C7_EQUIV_EDGE_FX1":
    m = EquivariantEdgeOrgan(edge_dim=24, executor_mode="FX1").to(dev)
    ckpt = AE02_CKPT_DIR / "C7_EQUIV_EDGE__FX1__episode_local__s20261207.pt"
elif spec == "C0_AE01":
    m = SemanticMemoryOrgan("C0_AE01", executor_mode="FX4", key_mode="hash64").to(dev)
    ckpt = AE02_CKPT_DIR / "C0_AE01__FX4__hash64__s20261207.pt"
elif spec.startswith("H"):
    hid, reg = spec.split("__")
    m = NonlinearHostOrgan(hid, edge_dim=24, regime=reg).to(dev)
    ckpt = AE02_CKPT_DIR / f"{hid}__{reg}__s20261207.pt"
else:
    oid, fx = spec.split("__")
    m = SemanticMemoryOrgan(oid, executor_mode=fx, key_mode="episode_local").to(dev)
    ckpt = AE02_CKPT_DIR / f"{oid}__{fx}__episode_local__s20261207.pt"

if ckpt.exists():
    m.load_state_dict(torch.load(ckpt, map_location=dev))
m.eval()

km = "hash64" if spec == "C0_AE01" else "episode_local"
batch = collate_ae02_batch(eps, vocab=vocab, lexical_mode=km, include_targets=False, device=dev)

with torch.no_grad():
    for _ in range(warmups):
        _ = m(batch)
    if torch.cuda.is_available():
        torch.cuda.synchronize()
    latencies_ms = []
    for _ in range(reps):
        t0 = time.perf_counter()
        _ = m(batch)
        if torch.cuda.is_available():
            torch.cuda.synchronize()
        latencies_ms.append((time.perf_counter() - t0) * 1000.0)

vram_mib = float(torch.cuda.max_memory_allocated() / (1024**2)) if torch.cuda.is_available() else 0.0
n_params = sum(p.numel() for p in m.parameters())
print(json.dumps({
    "spec": spec,
    "n_params": n_params,
    "peak_vram_mib": round(vram_mib, 2),
    "latencies_ms": [round(x, 4) for x in latencies_ms],
    "median_batch64_ms": round(sorted(latencies_ms)[len(latencies_ms)//2], 4),
}))
