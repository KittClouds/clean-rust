"""Transformers implementation of the pinned G-reasoner Qwen3 embedding ABI.

Uses the native Qwen3 decoder hidden state at the final non-padding token,
truncates the output vector to 1,024 coordinates, and L2-normalizes it. Query
and passage prompting follow the pinned G-reasoner config. This is an explicit
Transformers compatibility backend; parity with upstream vLLM output remains a
measured gate before its vectors are substituted into a released checkpoint.
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Sequence

import torch
import torch.nn.functional as F


QUERY_INSTRUCTION = (
    "Instruct: Given a web search query, retrieve relevant passages that answer the query\nQuery: "
)
MAX_SEQUENCE_LENGTH = 32768
OUTPUT_DIMENSION = 1024


def last_token_pool(last_hidden_state: torch.Tensor, attention_mask: torch.Tensor) -> torch.Tensor:
    """Pool the final non-padding token, supporting either padding direction."""

    if last_hidden_state.ndim != 3 or attention_mask.ndim != 2:
        raise ValueError("expected hidden state [B, L, D] and attention mask [B, L]")
    if last_hidden_state.shape[:2] != attention_mask.shape:
        raise ValueError("hidden-state sequence shape must match attention mask")
    lengths = attention_mask.to(dtype=torch.long).sum(dim=1)
    if (lengths == 0).any():
        raise ValueError("empty tokenized sequence cannot be pooled")
    last_position = torch.full_like(lengths, last_hidden_state.shape[1] - 1)
    right_padded_positions = lengths - 1
    positions = torch.where(attention_mask[:, -1].to(dtype=torch.bool), last_position, right_padded_positions)
    return last_hidden_state[torch.arange(last_hidden_state.shape[0], device=last_hidden_state.device), positions]


@dataclass(frozen=True, slots=True)
class QwenContract:
    model_id: str = "Qwen/Qwen3-Embedding-0.6B"
    revision: str = "97b0c614be4d77ee51c0cef4e5f07c00f9eb65b3"
    output_dimension: int = OUTPUT_DIMENSION
    max_sequence_length: int = MAX_SEQUENCE_LENGTH
    query_instruction: str = QUERY_INSTRUCTION
    passage_instruction: str | None = None
    normalize: bool = True


class Qwen3Encoder:
    def __init__(self, model_path: str, device: str = "cuda:0", contract: QwenContract = QwenContract()) -> None:
        from transformers import AutoModel, AutoTokenizer

        self.contract = contract
        self.device = torch.device(device)
        self.tokenizer = AutoTokenizer.from_pretrained(
            model_path,
            revision=contract.revision,
            padding_side="left",
            trust_remote_code=False,
        )
        self.model = AutoModel.from_pretrained(
            model_path,
            revision=contract.revision,
            dtype=torch.float16 if self.device.type == "cuda" else torch.float32,
            trust_remote_code=False,
        ).to(self.device)
        self.model.eval()
        self.tokenizer.padding_side = "left"

    def encode(self, texts: Sequence[str], *, is_query: bool, batch_size: int = 16) -> torch.Tensor:
        if batch_size <= 0:
            raise ValueError("batch_size must be positive")
        instruction = self.contract.query_instruction if is_query else self.contract.passage_instruction
        prepared = [f"{instruction or ''}{text}" for text in texts]
        outputs: list[torch.Tensor] = []
        with torch.inference_mode():
            for offset in range(0, len(prepared), batch_size):
                batch_text = prepared[offset : offset + batch_size]
                encoded = self.tokenizer(
                    batch_text,
                    padding=True,
                    truncation=True,
                    max_length=self.contract.max_sequence_length,
                    return_tensors="pt",
                )
                encoded = {key: value.to(self.device) for key, value in encoded.items()}
                hidden = self.model(**encoded).last_hidden_state
                pooled = last_token_pool(hidden, encoded["attention_mask"])
                pooled = pooled[..., : self.contract.output_dimension]
                if pooled.shape[-1] != self.contract.output_dimension:
                    raise RuntimeError("Qwen hidden width is below the frozen 1,024-dimension contract")
                if self.contract.normalize:
                    pooled = F.normalize(pooled.float(), p=2, dim=-1)
                outputs.append(pooled.to(device="cpu", dtype=torch.float32))
        if not outputs:
            return torch.empty((0, self.contract.output_dimension), dtype=torch.float32)
        return torch.cat(outputs, dim=0)


def _self_test() -> None:
    hidden = torch.tensor(
        [
            [[1.0, 2.0], [3.0, 4.0], [9.0, 9.0]],
            [[8.0, 8.0], [5.0, 6.0], [7.0, 8.0]],
        ]
    )
    mask = torch.tensor([[1, 1, 0], [0, 1, 1]])
    pooled = last_token_pool(hidden, mask)
    assert torch.equal(pooled, torch.tensor([[3.0, 4.0], [7.0, 8.0]]))
    assert QwenContract().query_instruction == QUERY_INSTRUCTION
    print("Qwen pooling and contract self-test: PASS")


if __name__ == "__main__":
    _self_test()

