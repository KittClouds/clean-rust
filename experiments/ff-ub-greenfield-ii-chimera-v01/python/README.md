# Neural adapters

`chimera_neural.graph_adapter` packs the exact minimum PyG `Data` fields consumed by the direct G-reasoner forward path: `x`, `rel_attr`, `edge_index`, `edge_type`, `num_nodes`, `num_relations`, and `feat_dim`. It accepts public start-node masks and returns node scores without calling an answer-generation model.

`chimera_neural.qwen_encoder` implements the G-reasoner query/passage prompting, final non-padding-token pooling, 1,024-dimensional output and normalization contract using Transformers. It is a compatibility backend; compare its vectors to the pinned upstream vLLM implementation before using them as a checkpoint-compatible replacement.

Run CPU-only adapter fixtures with:

```powershell
python -m chimera_neural.graph_adapter
python -m chimera_neural.qwen_encoder
```

No fixture loads model weights or initializes CUDA.

