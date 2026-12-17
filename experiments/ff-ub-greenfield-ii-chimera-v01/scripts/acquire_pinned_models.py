"""Acquire the public founding checkpoints at frozen Hub commit revisions."""

from __future__ import annotations

import argparse
from pathlib import Path

from huggingface_hub import snapshot_download


MODELS = {
    "greasoner": (
        "rmanluo/G-reasoner-34M",
        "a3a4ed2c62281e1c3e0551bd42f2072d9204674f",
        ["config.json", "model.pth", "README.md"],
    ),
    "qwen": (
        "Qwen/Qwen3-Embedding-0.6B",
        "97b0c614be4d77ee51c0cef4e5f07c00f9eb65b3",
        [
            "config.json",
            "config_sentence_transformers.json",
            "1_Pooling/config.json",
            "model.safetensors",
            "modules.json",
            "tokenizer.json",
            "tokenizer_config.json",
            "merges.txt",
            "vocab.json",
            "README.md",
        ],
    ),
}


def acquire(name: str, root: Path) -> Path:
    repo_id, revision, patterns = MODELS[name]
    destination = root / f"{name}-{revision}"
    snapshot_download(
        repo_id=repo_id,
        revision=revision,
        local_dir=destination,
        allow_patterns=patterns,
    )
    for required in ("config.json", "model.pth") if name == "greasoner" else ("config.json", "model.safetensors", "tokenizer.json"):
        path = destination / required
        if not path.is_file():
            raise FileNotFoundError(f"pinned snapshot is incomplete: {path}")
    print(f"ACQUIRED {repo_id}@{revision} -> {destination}")
    return destination


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", type=Path, default=Path(r"D:\phoenix-models\chimera"))
    parser.add_argument("--model", choices=("greasoner", "qwen", "all"), default="all")
    args = parser.parse_args()
    args.root.mkdir(parents=True, exist_ok=True)
    names = tuple(MODELS) if args.model == "all" else (args.model,)
    for name in names:
        acquire(name, args.root)


if __name__ == "__main__":
    main()
